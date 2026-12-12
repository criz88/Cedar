// Dump ivars, properties and methods of Objective-C classes from system images.
// Usage: swiftc -O dump-class.swift -o /tmp/dump-class
//        /tmp/dump-class <image>[:<image>...] <Class> [<Class>...]
import Foundation
import ObjectiveC
for p in CommandLine.arguments[1].split(separator: ":") { _ = dlopen(String(p), RTLD_LAZY) }
for name in CommandLine.arguments.dropFirst(2) {
  guard let cls: AnyClass = NSClassFromString(name) else { print("no class", name); continue }
  var sup = ""; var s: AnyClass? = class_getSuperclass(cls); while let c = s { sup += " : " + NSStringFromClass(c); s = class_getSuperclass(c) }
  print("== \(name)\(sup)")
  var n: UInt32 = 0
  if let iv = class_copyIvarList(cls, &n) { for i in 0..<Int(n) { let v = iv[i]; print("  ivar", String(cString: ivar_getName(v)!), (ivar_getTypeEncoding(v).map { String(cString: $0) } ?? "")) } }
  if let pr = class_copyPropertyList(cls, &n) { for i in 0..<Int(n) { print("  prop", String(cString: property_getName(pr[i])), String(cString: property_getAttributes(pr[i])!)) } }
  if let ms = class_copyMethodList(cls, &n) { for i in 0..<Int(n) { print("  -", NSStringFromSelector(method_getName(ms[i]))) } }
  if let ms = class_copyMethodList(object_getClass(cls), &n) { for i in 0..<Int(n) { print("  +", NSStringFromSelector(method_getName(ms[i]))) } }
}
