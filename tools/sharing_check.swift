import CoreGraphics
import Foundation
guard let arr = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { print("nil"); exit(0) }
for w in arr {
  let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
  guard owner.contains("WeChat") || owner.contains("微信") else { continue }
  let pid = w[kCGWindowOwnerPID as String] as? Int ?? -1
  let num = w[kCGWindowNumber as String] as? Int ?? -1
  let name = w[kCGWindowName as String] as? String ?? ""
  let share = w[kCGWindowSharingState as String] as? Int ?? -1
  let layer = w[kCGWindowLayer as String] as? Int ?? -999
  let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
  let ww = b["Width"] as? Double ?? 0, hh = b["Height"] as? Double ?? 0
  print("pid=\(pid) win=\(num) owner=\(owner) name=\(name.isEmpty ? "<空>" : name) layer=\(layer) size=\(Int(ww))x\(Int(hh)) sharingState=\(share)")
}
