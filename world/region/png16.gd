class_name Png16
extends RefCounted
## 16-bit greyscale PNG read and write (ticket 54's depth image). Godot's own PNG loader drops
## 16-bit samples to 8 bits, so the depth image goes through this instead. Samples are kept
## big-endian, as PNG stores them.

const SIGNATURE: PackedByteArray = [137, 80, 78, 71, 13, 10, 26, 10]

static var _crc_table: PackedInt64Array = PackedInt64Array()


## PNG bytes of a w × h 16-bit greyscale image; samples: w × h × 2 bytes, big-endian, rows north
## to south.
static func encode(w: int, h: int, samples: PackedByteArray) -> PackedByteArray:
	assert(samples.size() == w * h * 2)
	var row_len: int = w * 2
	var raw := PackedByteArray()
	for y: int in h:
		raw.append(0)  # filter: none
		raw.append_array(samples.slice(y * row_len, (y + 1) * row_len))
	var ihdr := PackedByteArray()
	ihdr.append_array(_u32(w))
	ihdr.append_array(_u32(h))
	ihdr.append_array(PackedByteArray([16, 0, 0, 0, 0]))  # depth 16, grey, deflate, none, no interlace
	var out := PackedByteArray()
	out.append_array(SIGNATURE)
	out.append_array(_chunk("IHDR", ihdr))
	out.append_array(_chunk("IDAT", raw.compress(FileAccess.COMPRESSION_DEFLATE)))
	out.append_array(_chunk("IEND", PackedByteArray()))
	return out


## { "w": int, "h": int, "samples": PackedByteArray (big-endian) }, or {} when the bytes are not
## a 16-bit greyscale non-interlaced PNG.
static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 8 or bytes.slice(0, 8) != SIGNATURE:
		return {}
	var pos: int = 8
	var w: int = 0
	var h: int = 0
	var idat := PackedByteArray()
	while pos + 8 <= bytes.size():
		var n: int = _read_u32(bytes, pos)
		var kind: String = bytes.slice(pos + 4, pos + 8).get_string_from_ascii()
		var body: PackedByteArray = bytes.slice(pos + 8, pos + 8 + n)
		pos += 12 + n
		if kind == "IHDR":
			w = _read_u32(body, 0)
			h = _read_u32(body, 4)
			if body[8] != 16 or body[9] != 0 or body[12] != 0:
				return {}
		elif kind == "IDAT":
			idat.append_array(body)
		elif kind == "IEND":
			break
	if w <= 0 or h <= 0:
		return {}
	var row_len: int = w * 2
	var raw: PackedByteArray = idat.decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != (row_len + 1) * h:
		return {}
	return {"w": w, "h": h, "samples": _unfilter(raw, row_len, h)}


static func _unfilter(raw: PackedByteArray, row_len: int, h: int) -> PackedByteArray:
	var out := PackedByteArray()
	for y: int in h:  # rows with filter 0 copy natively; others are fixed below
		var o: int = y * (row_len + 1)
		out.append_array(raw.slice(o + 1, o + 1 + row_len))
	var bpp: int = 2
	for y: int in h:
		var o: int = y * (row_len + 1)
		var f: int = raw[o]
		if f == 0:
			continue
		var d: int = y * row_len
		for i: int in row_len:
			var x: int = raw[o + 1 + i]
			var a: int = out[d + i - bpp] if i >= bpp else 0
			var b: int = out[d - row_len + i] if y > 0 else 0
			var c: int = out[d - row_len + i - bpp] if y > 0 and i >= bpp else 0
			match f:
				1:
					x += a
				2:
					x += b
				3:
					x += (a + b) >> 1
				4:
					x += _paeth(a, b, c)
			out[d + i] = x & 0xff
	return out


static func _paeth(a: int, b: int, c: int) -> int:
	var p: int = a + b - c
	var pa: int = absi(p - a)
	var pb: int = absi(p - b)
	var pc: int = absi(p - c)
	if pa <= pb and pa <= pc:
		return a
	if pb <= pc:
		return b
	return c


static func _chunk(kind: String, body: PackedByteArray) -> PackedByteArray:
	var tb: PackedByteArray = kind.to_ascii_buffer()
	var crc_in := PackedByteArray()
	crc_in.append_array(tb)
	crc_in.append_array(body)
	var out := PackedByteArray()
	out.append_array(_u32(body.size()))
	out.append_array(crc_in)
	out.append_array(_u32(_crc32(crc_in)))
	return out


static func _u32(v: int) -> PackedByteArray:
	return PackedByteArray([(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff])


static func _read_u32(b: PackedByteArray, at: int) -> int:
	return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3]


static func _crc32(data: PackedByteArray) -> int:
	if _crc_table.is_empty():
		_crc_table.resize(256)
		for n: int in 256:
			var c: int = n
			for k: int in 8:
				c = (0xEDB88320 ^ (c >> 1)) if (c & 1) else (c >> 1)
			_crc_table[n] = c
	var crc: int = 0xFFFFFFFF
	for byte: int in data:
		crc = _crc_table[(crc ^ byte) & 0xff] ^ (crc >> 8)
	return crc ^ 0xFFFFFFFF
