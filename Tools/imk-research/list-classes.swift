// List Objective-C classes in a system image, optionally filtered by a case-insensitive substring.
// Usage: swiftc -O list-classes.swift -o /tmp/list-classes && /tmp/list-classes <image> [filter]
import Foundation
import ObjectiveC
let path = CommandLine.arguments[1]
guard dlopen(path, RTLD_LAZY) != nil else { print("dlopen failed", String(cString: dlerror())); exit(1) }
var count: UInt32 = 0
guard let names = objc_copyClassNamesForImage(path, &count) else { print("no classes"); exit(0) }
let filter = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
for i in 0..<Int(count) {
  let n = String(cString: names[i])
  if filter.isEmpty || n.range(of: filter, options: .caseInsensitive) != nil { print(n) }
}
print("total", count)
