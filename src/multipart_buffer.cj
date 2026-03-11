package opencj::multipart

class BufferReader <: InputStream & Seekable {
    let input: InputStream
    let buffer: ByteBuffer
    let innerBuf: Array<Byte> = Array<Byte>(bufSize, repeat: 0)
    var rawReadLength: Int64 = 0 // 原始流读取数
    var bufReadPos: Int64 = 0 // 缓存读取位置

    public prop capacity: Int64 {
        get() {
            this.buffer.capacity
        }
    }

    public prop length: Int64 {
        get() {
            this.buffer.length
        }
    }

    public prop remainLength: Int64 {
        get() {
            this.buffer.remainLength
        }
    }

    BufferReader(input: InputStream) {
        this.input = input
        this.buffer = ByteBuffer()
    }

    func readRaw(expectCount: Int64) {
        while (this.rawReadLength - expectCount - 1 < this.bufReadPos) { // 直到足够缓存
            let readCount = this.input.read(innerBuf)
            if (readCount == 0) {
                return
            }
            this.buffer.write(innerBuf[..readCount])
            rawReadLength += readCount
        }
    }

    public func read(buf: Array<Byte>): Int64 {
        this.readRaw(buf.size)
        let readCount = this.buffer.read(buf)
        this.bufReadPos += readCount
        return readCount
    }

    public func seek(sp: SeekPosition): Int64 {
        return this.buffer.seek(sp)
    }
}
