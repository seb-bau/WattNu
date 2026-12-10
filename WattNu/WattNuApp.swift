import SwiftUI
import UIKit
import MSAL

@main
struct DatLaeuftApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session = SessionStore()
    @StateObject private var locationStore = LocationStore()
    @StateObject private var navigation = AppNavigationStore()
    @StateObject private var pushNotifications = PushNotificationManager.shared
    @StateObject private var processInfos =
        ProcessInfoStore.shared

    var body: some Scene {
        WindowGroup {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--commission-tab-tests") {
                CommissionDetailTabsTestView()
            } else if ProcessInfo.processInfo.arguments.contains("--list-refresh-tests") {
                ListRefreshLayoutTestView()
            } else if ProcessInfo.processInfo.arguments.contains("--map-tests") {
                OrderMapLayoutTestView()
            } else if ProcessInfo.processInfo.arguments.contains("--inspection-category-tests") {
                InspectionCategoryLayoutTestView()
            } else if ProcessInfo.processInfo.arguments.contains("--inspection-action-tests") {
                InspectionNotPresentLayoutTestView()
            } else if ProcessInfo.processInfo.arguments.contains("--playground-location-tests") {
                PlaygroundLocationTestView()
            } else if ProcessInfo.processInfo.arguments.contains("--layout-tests") {
                MobileLayoutTestView()
            } else if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                Color.clear
            } else {
                appContent
            }
#else
            appContent
#endif
        }
    }

    private var appContent: some View {
        RootView()
            .environmentObject(session)
            .environmentObject(session.inspectionStore)
            .environmentObject(session.commissionStore)
            .environmentObject(session.localSettings)
            .environmentObject(locationStore)
            .environmentObject(navigation)
            .environmentObject(pushNotifications)
            .environmentObject(processInfos)
            .onOpenURL { url in
                _ = MSALPublicClientApplication.handleMSALResponse(
                    url,
                    sourceApplication: nil
                )
            }
            .task {
                async let sessionTask: Void = session.bootstrap()
                async let notificationTask: Void = pushNotifications.prepareAtLaunch()
                _ = await (sessionTask, notificationTask)
                await synchronizePushDevice()
                await synchronizeProcessInfoBadge()
            }
            .task(id: scenePhase) {
                if scenePhase == .active {
                    await session.reportSynchronizationProblemsPeriodically()
                }
            }
            .onChange(of: session.user?.id) { _, _ in
                navigation.mapCommissions = nil

                Task {
                    await synchronizePushDevice()
                    await synchronizeProcessInfoBadge()
                }
            }
            .onChange(of: pushNotifications.deviceToken) { _, _ in
                Task {
                    await synchronizePushDevice()
                }
            }
            .onChange(of: pushNotifications.authorizationStatus) { _, _ in
                Task {
                    await synchronizePushDevice()
                }
            }
            .onChange(of: scenePhase) { _, newValue in
                session.inspectionStore.setActive(newValue == .active)
                session.commissionStore.setActive(newValue == .active)

                if newValue == .active {
                    navigation.commissionListRevision += 1

                    Task {
                        await session.loadMobileConfig()
                        await pushNotifications.refreshAuthorizationStatus()
                        await synchronizePushDevice()
                        await synchronizeProcessInfoBadge()
                    }
                }
            }
            .onChange(
                of: pushNotifications.notificationRevision
            ) { _, _ in
                Task {
                    await synchronizeProcessInfoBadge()
                }
            }
    }

    private func synchronizePushDevice() async {
        let appVersion = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String

        await session.synchronizePushDevice(
            deviceToken: pushNotifications.deviceToken,
            notificationsDenied: pushNotifications.isDenied,
            installationId: pushNotifications.installationId,
            appVersion: appVersion,
            deviceName: UIDevice.current.model
        )
    }
    
    private func synchronizeProcessInfoBadge()
    async {
        if session.user == nil {
            processInfos.reset()
            return
        }

        await processInfos.refresh(
            apiClient: session.apiClient
        )
    }
}
