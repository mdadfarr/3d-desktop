import ApplicationServices

/// Short ways to ask another app something.
extension AXUIElement {
    func read(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(self, name as CFString, &value)
        return value
    }

    /// Where it is, measured from the top left corner of the screen.
    /// This is one question for the place and the size together, because a busy app answers slowly.
    var frame: CGRect? {
        var answer: CFArray?
        let names = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        AXUIElementCopyMultipleAttributeValues(self, names, AXCopyMultipleAttributeOptions(), &answer)
        guard let values = answer as? [AnyObject], values.count == 2,
              values.allSatisfy({ CFGetTypeID($0) == AXValueGetTypeID() }) else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(values[0] as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(values[1] as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }
}
