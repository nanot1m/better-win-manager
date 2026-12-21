import BetterWMCore
import Cocoa
import ApplicationServices

final class WindowObserver {
    private var observers: [pid_t: AXObserver] = [:]
    private let onNewWindow: (AXWindow) -> Void
    private let onFocusChange: () -> Void
    private let onTitleChange: (pid_t) -> Void
    /// A window of the app was destroyed; the element is gone, so only the app is known.
    private let onDestroyed: (pid_t) -> Void

    init(onNewWindow: @escaping (AXWindow) -> Void, onFocusChange: @escaping () -> Void, onTitleChange: @escaping (pid_t) -> Void,
         onDestroyed: @escaping (pid_t) -> Void) {
        self.onNewWindow = onNewWindow
        self.onFocusChange = onFocusChange
        self.onTitleChange = onTitleChange
        self.onDestroyed = onDestroyed
        for app in NSWorkspace.shared.runningApplications { observe(app) }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.observe(app) }
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.unobserve(app.processIdentifier)
            }
        }
    }

    deinit {
        for obs in observers.values {
            let src = AXObserverGetRunLoopSource(obs)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }
    }

    private func unobserve(_ pid: pid_t) {
        guard let obs = observers.removeValue(forKey: pid) else { return }
        let src = AXObserverGetRunLoopSource(obs)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
    }

    private func observe(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, app.processIdentifier != getpid(),
              observers[app.processIdentifier] == nil else { return }
        let pid = app.processIdentifier
        var obs: AXObserver?
        let cb: AXObserverCallback = { _, element, notification, refcon in
            let me = Unmanaged<WindowObserver>.fromOpaque(refcon!).takeUnretainedValue()
            switch notification as String {
            case kAXWindowCreatedNotification: break
            case kAXTitleChangedNotification:
                // Registered on the app, so it also fires for tabs, toolbars and such; only window titles matter here.
                var role: CFTypeRef?
                guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
                      role as? String == kAXWindowRole else { return }
                var pid: pid_t = 0
                AXUIElementGetPid(element, &pid)
                me.onTitleChange(pid)
                return
            case kAXUIElementDestroyedNotification:
                var pid: pid_t = 0
                AXUIElementGetPid(element, &pid)
                me.onDestroyed(pid)
                me.onFocusChange()
                return
            default: me.onFocusChange(); return
            }
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            let w = AXWindow(element: element, pid: pid)
            // Subrole is often not set yet at creation time; the snapshot that follows checks it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { me.onNewWindow(w) }
        }
        guard AXObserverCreate(pid, cb, &obs) == .success, let obs else { return }
        let appEl = AXResponsiveness.application(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(obs, appEl, kAXWindowCreatedNotification as CFString, refcon)
        // Moves and resizes come from the window server for every tracked window; Accessibility only tells what
        // the window server cannot: creation, focus, titles, minimizing, destruction.
        for n in [kAXFocusedWindowChangedNotification, kAXWindowMiniaturizedNotification, kAXUIElementDestroyedNotification, kAXTitleChangedNotification] {
            AXObserverAddNotification(obs, appEl, n as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        observers[pid] = obs
    }
}
