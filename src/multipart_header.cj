package opencj::multipart

let emptyHeaderValueList = ArrayList<String>()

public class MIMEHeader <: Resource {
    let data: HashMap<String, ArrayList<String>> = HashMap<String, ArrayList<String>>()

    private var _isClosed: Bool = false

    public func add(key: String, val: String): Unit {
        let _key = canonicalMIMEHeaderKey(key)
        let list = data.get(_key) ?? ArrayList<String>()
        list.add(val)
        data[_key] = list
    }

    public func set(key: String, val: String): Unit {
        let _key = canonicalMIMEHeaderKey(key)
        let list = data.get(_key) ?? ArrayList<String>()
        list.clear()
        list.add(val)
        data[_key] = list
    }

    public func get(key: String): String {
        if (data.isEmpty()) {
            return ""
        }
        let _key = canonicalMIMEHeaderKey(key)
        if (let Some(list) <- data.get(_key)) {
            if (!list.isEmpty()) {
                return list[0]
            }
        }
        return ""
    }

    public func values(key: String): ArrayList<String> {
        let _key = canonicalMIMEHeaderKey(key)
        emptyHeaderValueList.clear()
        data.get(_key) ?? emptyHeaderValueList
    }

    public func delete(key: String): Unit {
        let _key = canonicalMIMEHeaderKey(key)
        data.remove(_key)
    }

    public func isClosed(): Bool {
        _isClosed
    }

    public func close(): Unit {
        if (_isClosed) {
            return
        }
        _isClosed = true
        if (!data.isEmpty()) {
            for ((_, v) in data) {
                v.clear()
            }
            data.clear()
        }
    }

    ~init() {
        if (_isClosed) {
            return
        }
        _isClosed = true
        if (!data.isEmpty()) {
            for ((_, v) in data) {
                v.clear()
            }
            data.clear()
        }
    }
}

func canonicalMIMEHeaderKey(s: String): String {
    var upper = true
    for (c in s) {
        if (upper && b'a' <= c && c <= b'z') {
            let v = canonicalMIMEHeaderKey(s.toArray())
            return v[0]
        }
        if (!upper && b'A' <= c && c <= b'Z') {
            let v = canonicalMIMEHeaderKey(s.toArray())
            return v[0]
        }
        upper = c == b'-'
    }
    return s
}

const toLower = b'a' - b'A'

func canonicalMIMEHeaderKey(a: Array<Byte>): (String, Bool) {
    if (a.size == 0) {
        return ("", false)
    }
    var upper = true
    for (i in 0..a.size) {
        var c = a[i]
        // Canonicalize: first letter upper case
        // and upper case after each dash.
        // (Host, User-Agent, If-Modified-Since).
        // MIME headers are ASCII only, so no Unicode issues.
        if (upper && b'a' <= c && c <= b'z') {
            c -= toLower
        } else if (!upper && b'A' <= c && c <= b'Z') {
            c += toLower
        }
        a[i] = c
        upper = c == b'-' // for next time
    }
    return (String.fromUtf8(a), true)
}
