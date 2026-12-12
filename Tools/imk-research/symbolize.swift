import Foundation
import MachO
// Annotate `dyld_info -disassemble` output with the selector each objc_msgSend stub sends.
// Shared-cache code calls `objc_msgSend$<selector>` stubs (adrp/add or adrp/ldr of the selector,
// then a branch); this decodes the stub in this process's copy of the shared cache.
// Usage: swiftc -O symbolize.swift -o /tmp/symbolize
//        dyld_info -arch arm64e -disassemble <image> | /tmp/symbolize <image>[:<image>...] > out.txt
for p in CommandLine.arguments[1].split(separator: ":") { _ = dlopen(String(p), RTLD_LAZY) }
var slide = 0
for i in 0..<_dyld_image_count() where String(cString: _dyld_get_image_name(i)).hasSuffix("InputMethodKit") {
  slide = _dyld_get_image_vmaddr_slide(i)
}
func read32(_ a: UInt) -> UInt32 { UnsafePointer<UInt32>(bitPattern: a)!.pointee }
func sel(atStub stub: UInt) -> String? {
  let a = stub &+ UInt(bitPattern: slide)
  let i0 = read32(a), i1 = read32(a + 4)
  guard i0 & 0x9F000000 == 0x90000000 else { return nil }
  let isAdd = i1 & 0xFFC00000 == 0x91000000
  guard isAdd || i1 & 0xFFC00000 == 0xF9400000 else { return nil }
  let immlo = UInt64((i0 >> 29) & 3), immhi = UInt64((i0 >> 5) & 0x7FFFF)
  var imm = Int64(bitPattern: ((immhi << 2) | immlo) << 12)
  if imm & (1 << 32) != 0 { imm -= (1 << 33) }
  let page = UInt(bitPattern: Int(Int64(a & ~0xFFF) + imm))
  let off = UInt((i1 >> 10) & 0xFFF) * (isAdd ? 1 : 8)
  let selref = page + off
  let raw = isAdd ? selref : UnsafePointer<UInt>(bitPattern: selref)!.pointee
  guard let p = UnsafePointer<CChar>(bitPattern: raw), raw > 0x100000 else { return nil }
  let s = String(cString: p)
  return s.count < 200 && s.allSatisfy({ $0.isASCII }) ? s : nil
}
let re = try! NSRegularExpression(pattern: "\\s(bl|b)\\s+0x([0-9a-fA-F]+)")
while let line = readLine() {
  var out = line
  if let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), let r = Range(m.range(at: 2), in: line), let addr = UInt(line[r], radix: 16), let s = sel(atStub: addr) {
    out += "   ; [" + s + "]"
  }
  print(out)
}
