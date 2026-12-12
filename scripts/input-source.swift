#!/usr/bin/env swift
// Register / enable / select / inspect the Yuanpin input source through Text Input Sources.
// Usage: swift scripts/input-source.swift (register <app>|enable|disable|select|status)
import Carbon
import Foundation

let bundleID = "app.yuanpin.inputmethod.Yuanpin"
let modeID = bundleID + ".Hans"

func sources() -> [TISInputSource] {
    let filter = [kTISPropertyBundleID as String: bundleID] as CFDictionary
    return (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]) ?? []
}

func property(_ source: TISInputSource, _ key: CFString) -> Any? {
    guard let raw = TISGetInputSourceProperty(source, key) else { return nil }
    return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue()
}

func mode() -> TISInputSource? {
    sources().first { property($0, kTISPropertyInputSourceID) as? String == modeID }
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "register":
    guard let path = args.dropFirst().first else { fatalError("register needs the app path") }
    let status = TISRegisterInputSource(URL(fileURLWithPath: path) as CFURL)
    print("register:", status == noErr ? "ok" : "error \(status)")
case "enable":
    guard let source = mode() else { print("not registered (log out and in once after the first install)"); exit(1) }
    print("enable:", TISEnableInputSource(source) == noErr ? "ok" : "failed")
case "disable":
    guard let source = mode() else { exit(0) }
    print("disable:", TISDisableInputSource(source) == noErr ? "ok" : "failed")
case "select":
    guard let source = mode() else { print("not registered"); exit(1) }
    print("select:", TISSelectInputSource(source) == noErr ? "ok" : "failed")
default:
    for source in sources() {
        let id = property(source, kTISPropertyInputSourceID) as? String ?? "?"
        let enabled = property(source, kTISPropertyInputSourceIsEnabled) as? Bool ?? false
        let selected = property(source, kTISPropertyInputSourceIsSelected) as? Bool ?? false
        print(id, "enabled=\(enabled)", "selected=\(selected)")
    }
    if sources().isEmpty { print("not registered") }
}
