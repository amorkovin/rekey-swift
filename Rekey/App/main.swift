import AppKit

// Entry point. A plain AppKit app: no storyboard, no SwiftUI App scene. LSUIElement (Info.plist)
// keeps it out of the Dock; the activation policy is set explicitly as well.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
