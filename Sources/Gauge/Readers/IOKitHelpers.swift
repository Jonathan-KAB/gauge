import Foundation
import IOKit

/// Iterates every IORegistry service matching `className`, handing its property dictionary to `body`.
func forEachIOService(_ className: String, _ body: (io_object_t, [String: Any]) -> Void) {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { return }
    defer { IOObjectRelease(iterator) }
    while case let service = IOIteratorNext(iterator), service != 0 {
        var props: Unmanaged<CFMutableDictionary>?
        if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
           let dict = props?.takeRetainedValue() as? [String: Any] {
            body(service, dict)
        }
        IOObjectRelease(service)
    }
}

extension Dictionary where Key == String, Value == Any {
    func int(_ key: String) -> Int? {
        if let n = self[key] as? NSNumber { return n.intValue }
        return nil
    }
    func double(_ key: String) -> Double? {
        if let n = self[key] as? NSNumber { return n.doubleValue }
        return nil
    }
}
