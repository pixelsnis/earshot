// Prints what the scene shows, worked out by Earshot's own code: search results, curves and the finished sound.
import Foundation

let library = try Library(URL(fileURLWithPath: CommandLine.arguments[1]))
let query = "hd 6xx"
var searches: [String: [[String]]] = [:]
for n in 1...query.count { let typed = String(query.prefix(n)); searches[typed] = library.search(typed).map { [$0.name, $0.source] } }

let headphone = library.search(query, limit: 1)[0], tuning = library.tuning(headphone)
var gains = tuning.centers
// The picks in scene/index.tsx: a step more bass and a step less treble. Warmth and vocals stay on the target.
gains[0] += Axis.all[0].step; gains[3] -= Axis.all[3].step

func rounded(_ v: [Double]) -> [Double] { v.map { ($0 * 100).rounded() / 100 } }
let out: [String: Any] = [
    "count": library.headphones.count, "name": headphone.name, "searches": searches,
    "stock": rounded(tuning.stock!), "reference": rounded(tuning.reference!), "heard": rounded(tuning.heard(tuning.filters(gains))),
    "fractions": (0..<4).map { i in let r = tuning.range(i); return (gains[i] - r.lowerBound) / (r.upperBound - r.lowerBound) },
]
print(String(data: try JSONSerialization.data(withJSONObject: out, options: .sortedKeys), encoding: .utf8)!)
