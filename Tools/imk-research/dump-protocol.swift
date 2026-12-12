// Print the method list of Objective-C protocols defined in InputMethodKit.
// Usage: swiftc dump-protocol.swift -o /tmp/dump-protocol && /tmp/dump-protocol IMKCandidatesDelegate
import Foundation
import ObjectiveC
_ = dlopen("/System/Library/Frameworks/InputMethodKit.framework/InputMethodKit", RTLD_LAZY)
for name in CommandLine.arguments.dropFirst() {
  guard let p = objc_getProtocol(name) else { print("no", name); continue }
  print("==", name)
  for (req, inst) in [(true, true), (false, true), (true, false), (false, false)] {
    var n: UInt32 = 0
    if let m = protocol_copyMethodDescriptionList(p, req, inst, &n) {
      for i in 0..<Int(n) { print(req ? "  req" : "  opt", inst ? "-" : "+", NSStringFromSelector(m[i].name!), String(cString: m[i].types!)) }
    }
  }
}
