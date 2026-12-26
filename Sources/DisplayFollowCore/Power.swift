import Foundation
import IOKit
import IOKit.pwr_mgt

/// The system's power capabilities, as published by `IOPMrootDomain`. Read from the kernel on every
/// call, so it can't go stale like this process's own view of the displays.
public enum Power {
    /// `kIOPMSystemCapabilityGraphics` in IOKit/pwr_mgt/IOPM.h.
    static let graphicsCapability = 0x02

    /// True on a full wake, false while asleep or in a dark wake (a maintenance wake with the screens
    /// off), nil if the value can't be read.
    public static func hasGraphics() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        guard let value = IORegistryEntryCreateCFProperty(root, "System Capabilities" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else { return nil }
        return value.intValue & graphicsCapability != 0
    }

    /// Whether macOS has the displays powered, by the assertion powerd holds while they are; nil if it can't be read.
    /// While they sleep macOS can still list displays, awake, under other IDs. Also true with no display on at all.
    public static func displaysPowered() -> Bool? {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
              let byProcess = result?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return nil }
        return byProcess.values.joined().contains {
            $0[kIOPMAssertionNameKey] as? String == "Powerd - Prevent sleep while display is on"
        }
    }

    /// Seconds since the keyboard or pointer was last used; nil if it can't be read.
    public static func idleTime() -> TimeInterval? {
        let hid = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard hid != 0 else { return nil }
        defer { IOObjectRelease(hid) }
        return (IORegistryEntryCreateCFProperty(hid, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber).map { $0.doubleValue / 1e9 }
    }

    /// Whether the laptop lid is closed (`AppleClamshellState`); nil on a Mac without a lid or if it can't be read.
    public static func lidClosed() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }
}
