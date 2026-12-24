import Carbon.HIToolbox
import Foundation

/// Control + Option + Q quits from anywhere, even when another app is active.
enum QuitKey {
    static func install() {
        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let quit: EventHandlerUPP = { _, _, _ in
            print("Bye!")
            exit(0)
        }
        InstallEventHandler(GetApplicationEventTarget(), quit, 1, &pressed, nil, nil)

        var key: EventHotKeyRef?
        RegisterEventHotKey(
            UInt32(kVK_ANSI_Q),
            UInt32(controlKey | optionKey),
            EventHotKeyID(signature: 0x3344_4454, id: 1),
            GetApplicationEventTarget(),
            0,
            &key
        )
    }
}
