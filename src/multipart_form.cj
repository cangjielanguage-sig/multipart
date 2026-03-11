package opencj::multipart

public class MulitpartForm <: Resource {
    let _value: HashMap<String, ArrayList<String>> = HashMap<String, ArrayList<String>>()
    let _file: HashMap<String, ArrayList<MultipartFile>> = HashMap<String, ArrayList<MultipartFile>>()

    var __value: ?Map<String, Array<String>> = None
    var __file: ?Map<String, Array<MultipartFile>> = None

    private var _isClosed: Bool = false

    public prop values: Map<String, Array<String>> {
        get() {
            if (__value.isNone()) {
                let value = HashMap<String, Array<String>>()
                for ((k, v) in _value) {
                    value[k] = v.toArray()
                }
                __value = value
            }
            __value.getOrThrow()
        }
    }

    public prop files: Map<String, Array<MultipartFile>> {
        get() {
            if (__file.isNone()) {
                let value = HashMap<String, Array<MultipartFile>>()
                for ((k, v) in _file) {
                    value[k] = v.toArray()
                }
                __file = value
            }
            __file.getOrThrow()
        }
    }

    public func isClosed(): Bool {
        _isClosed
    }

    public func close(): Unit {
        if (_isClosed) {
            return
        }
        _isClosed = true
        if (!_value.isEmpty()) {
            for ((_, v) in _value) {
                v.clear()
            }
            _value.clear()
        }
        if (!_file.isEmpty()) {
            for ((_, v) in _file) {
                for (f in v) {
                    f.close()
                }
                v.clear()
            }
            _file.clear()
        }
        if (let Some(value) <- __value) {
            value.clear()
        }
        if (let Some(file) <- __file) {
            file.clear()
        }
    }

    ~init() {
        if (_isClosed) {
            return
        }
        _isClosed = true
        if (!_value.isEmpty()) {
            for ((_, v) in _value) {
                v.clear()
            }
            _value.clear()
        }
        if (!_file.isEmpty()) {
            for ((_, v) in _file) {
                for (f in v) {
                    f.close()
                }
                v.clear()
            }
            _file.clear()
        }
        if (let Some(value) <- __value) {
            value.clear()
        }
        if (let Some(file) <- __file) {
            file.clear()
        }
    }
}
