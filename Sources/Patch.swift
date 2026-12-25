import Foundation

// Offsets in the animation count extended grapheme clusters, never UTF-8 bytes.
struct CodeRow {
    enum Kind { case context, added, removed }
    let number: Int
    let kind: Kind
    let text: String
    let start: Int
    let prefix: Int
    let length: Int
    var end: Int { start + length }
    func shown(at step: Int) -> String {
        guard kind == .added && step < end else { return text }
        return String(text.prefix(prefix + max(0, step - start)))
    }
}

struct Patch {
    let path: String
    let before: String
    let after: String
    let rows: [CodeRow]
    let steps: Int
    let plus: Int
    let minus: Int
    let clipped: Bool

    init(path: String, before: String, after: String) {
        self.path = path
        self.before = before
        self.after = after
        func lines(_ s: String) -> [String] {
            if s.isEmpty { return [] }
            var a = s.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
            if a.last == "" { a.removeLast() }
            return a
        }
        let a = lines(before), b = lines(after)
        let head = zip(a,b).prefix { $0 == $1 }.count
        let tail = zip(a.dropFirst(head).reversed(), b.dropFirst(head).reversed()).prefix { $0 == $1 }.count
        let x = a.count - tail, y = b.count - tail
        var removed = Set<Int>(), added = Set<Int>()
        // Bound the work of CollectionDifference for generated files and giant rewrites.
        if (x-head) * (y-head) <= 350_000 && max(x,y)-head <= 2000 {
            for edit in b[head..<y].difference(from: a[head..<x]) {
                switch edit {
                case .remove(let i,_,_): removed.insert(head+i)
                case .insert(let i,_,_): added.insert(head+i)
                }
            }
        } else {
            removed = Set(head..<x)
            added = Set(head..<y)
        }
        plus = added.count
        minus = removed.count
        var result = [CodeRow](), total = 0, truncated = false
        func append(_ n: Int, _ kind: CodeRow.Kind, _ s: String, old: String = "") {
            guard result.count < 1200 else { truncated = true; return }
            let t = String(s.prefix(500))
            if t.utf8.count != s.utf8.count { truncated = true }
            let prefix = kind == .added ? zip(t,old).prefix { $0 == $1 }.count : 0
            let duration = kind == .context ? 0 : (kind == .removed ? 4 : max(1, t.count - prefix))
            result.append(CodeRow(number:n, kind:kind, text:t, start:total, prefix:prefix, length:duration))
            total += duration
        }
        var i = 0, j = 0
        while i < a.count || j < b.count {
            let old = i, new = j
            while removed.contains(i) { i += 1 }
            while added.contains(j) { j += 1 }
            if old != i || new != j {
                for k in old..<i { append(k+1, .removed, a[k]) }
                for k in new..<j { append(k+1, .added, b[k], old: old+k-new < i ? a[old+k-new] : "") }
            } else {
                guard j < b.count && i < a.count else { break }
                let near = (1...3).contains { d in
                    added.contains(j-d) || added.contains(j+d) || removed.contains(i-d) || removed.contains(i+d)
                }
                if near { append(j+1, .context, b[j]) }
                i += 1
                j += 1
            }
        }
        rows = result
        steps = total
        clipped = truncated
    }

    static let demo = Patch(path:"demo/softmax.py", before:"", after:"""
    import numpy as np

    x = np.array([1., 2., 3.])
    w = np.exp(x - x.max())
    p = w / w.sum()
    print(p.round(3))
    """)
}
