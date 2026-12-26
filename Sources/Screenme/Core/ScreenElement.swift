import AppKit
import ApplicationServices

/// A button, a link, a piece of text or an area of another app, as Accessibility describes it.
struct ScreenElement: Equatable {
    /// `button "Save"`. Nil when it has neither a role nor a name.
    var name: String?
    /// Global points, top-left origin.
    var frame: CGRect
    var pid: pid_t

    /// The element at a point in global top-left coordinates, in the frontmost app there. Asks that app: not on the main thread.
    static func at(_ point: CGPoint) -> ScreenElement? {
        element(in: AXUIElementCreateSystemWide(), at: point)
    }

    /// The element at a point under Screenme's own windows, which would answer for themselves there.
    static func below(_ point: CGPoint) async -> ScreenElement? {
        guard let window = OnScreenWindow.others().first(where: { $0.bounds.contains(point) }) else { return nil }
        await AppAccessibility.open(window.pid)
        let app = AXUIElementCreateApplication(window.pid)
        // A browser answers with what it knew before the question and looks inside the page meanwhile: ask twice.
        _ = element(in: app, at: point)
        try? await Task.sleep(for: .milliseconds(30))
        return element(in: app, at: point)
    }

    private static func element(in root: AXUIElement, at point: CGPoint) -> ScreenElement? {
        AXUIElementSetMessagingTimeout(root, 0.3)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &found) == .success, var hit = found else { return nil }
        // The text of a button is an element of its own: the button is what was meant.
        if let role = string(kAXRoleAttribute, of: hit), role == kAXStaticTextRole || role == kAXImageRole, let parent = parent(of: hit),
           let parentRole = string(kAXRoleAttribute, of: parent), controls.contains(parentRole) {
            hit = parent
        }
        // A whole page or window is nothing in particular.
        if let role = string(kAXRoleAttribute, of: hit), ["AXWebArea", kAXWindowRole, kAXApplicationRole].contains(role) { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, let frame = frame(of: hit) else { return nil }
        // Never what was typed: not a field's value, nor the text inside an editor. The value of other text is what is on screen.
        let isText = string(kAXRoleAttribute, of: hit) == kAXStaticTextRole
        let text = isText && !isEditable(hit) ? string(kAXValueAttribute, of: hit) : nil
        let name = [string(kAXTitleAttribute, of: hit), string(kAXDescriptionAttribute, of: hit), text].compactMap { $0 }.first { !$0.isEmpty }
        return ScreenElement(name: describe(role: string(kAXRoleDescriptionAttribute, of: hit) ?? string(kAXRoleAttribute, of: hit), name: name),
                             frame: frame, pid: pid)
    }

    /// Whether a piece of text is inside something the user types in: a field, or an editor in a web page.
    private static func isEditable(_ text: AXUIElement) -> Bool {
        if value("AXEditableAncestor", of: text) != nil { return true }
        var ancestor = parent(of: text)
        while let element = ancestor, let role = string(kAXRoleAttribute, of: element), role != kAXWindowRole, role != kAXApplicationRole {
            if [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role) { return true }
            ancestor = parent(of: element)
        }
        return false
    }

    private static let controls: Set<String> = [kAXButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXCheckBoxRole, kAXRadioButtonRole,
                                                kAXMenuItemRole, "AXLink", "AXHeading"]

    private static func value(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func string(_ attribute: String, of element: AXUIElement) -> String? { value(attribute, of: element) as? String }

    private static func parent(of element: AXUIElement) -> AXUIElement? {
        guard let parent = value(kAXParentAttribute, of: element), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
        return (parent as! AXUIElement)
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let value = value("AXFrame", of: element), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &frame) ? frame : nil
    }

    /// `button "Save"`, `button`, or nil when there is nothing to say. Long names are cut at the last word within
    /// 80 characters: half an address would not be recognized as one, and so not hidden.
    static func describe(role: String?, name: String?) -> String? {
        var role = role?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if role.hasPrefix("AX") { role = String(role.dropFirst(2)).lowercased() }
        var name = name?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ") ?? ""
        if name.count > 80 { 
            let start = name.prefix(80)
            name = start[..<(start.lastIndex(of: " ") ?? start.endIndex)] + "…"
        }
        let parts = [role, name.isEmpty ? "" : "\"\(name)\""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// Chromium browsers and Electron apps describe what is inside their pages only when an app like Screenme asks them to.
/// They take a couple of seconds to start. On during a recording; `stop` puts back what `open` changed.
@MainActor
enum AppAccessibility {
    private static var isOn = false
    /// For each app asked: the attribute that was off before, or nil when there was nothing to turn on.
    private static var opened: [pid_t: Task<String?, Never>] = [:]
    /// The last `stop`, still putting apps back: a new recording asks them after it.
    private static var closing: Task<Void, Never>?

    static func start() { isOn = true }

    static func open(_ pid: pid_t) {
        guard isOn, opened[pid] == nil, Permission.accessibility.isGranted else { return }
        let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        let attribute = BrowserPage.isChromium(bundleID) ? "AXEnhancedUserInterface" : "AXManualAccessibility"
        opened[pid] = Task.detached { [closing] in
            await closing?.value
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.5)
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
            guard value as? Bool != true else { return nil }
            // Chrome turns it on and reports an error all the same.
            AXUIElementSetAttributeValue(element, attribute as CFString, kCFBooleanTrue)
            return attribute
        }
    }

    static func stop() {
        isOn = false
        closing = Task.detached { [opened] in
            for (pid, changed) in opened {
                guard let attribute = await changed.value else { continue }
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), attribute as CFString, kCFBooleanFalse)
            }
        }
        opened.removeAll()
    }
}
