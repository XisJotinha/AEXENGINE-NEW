package backend;

import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.ds.IntMap;
import sys.FileSystem;
import sys.io.File;
import sys.io.FileInput;

// Roda ANTES de carregar: chart com 100 MB+ vira .aex + .json leve, original em .json.bak.
// Le o arquivo em pedacos de 64 KB, sem colocar o JSON inteiro na memoria.
class AexConverter
{
	static inline var LIMIT:Float = 100 * 1024 * 1024;
	static inline var UNIT:Float = 1 / 1024; // ms

	static var input:FileInput;
	static var buf:Bytes;
	static var len:Int = 0;
	static var pos:Int = 0;

	public static function prepare(jsonPath:String):Void
	{
		var base = haxe.io.Path.withoutExtension(jsonPath);
		var aex = base + '.aex';
		var bak = jsonPath + '.bak';
		var tmp = jsonPath + '.tmp';
		if (!FileSystem.exists(jsonPath) || FileSystem.exists(aex) || FileSystem.exists(bak)) return;
		if (FileSystem.stat(jsonPath).size < LIMIT) return;

		// passada 1: copia o JSON sem as notas
		var out = File.write(tmp, true);
		scan(jsonPath, c -> out.writeByte(c), null);
		out.close();

		var root:Dynamic = haxe.Json.parse(File.getContent(tmp));
		var song:Dynamic = Std.isOfType(root.song, String) ? root : root.song;
		if (song == null) song = root;
		var sections:Array<Dynamic> = song.notes;
		var format:String = song.format;
		var old = format == null || !StringTools.startsWith(format, 'psych_v1');

		// passada 2: conta as notas por lane e por instante
		var lanes:Array<IntMap<Int>> = [for (_ in 0...8) new IntMap<Int>()];
		var holds:Array<Array<Dynamic>> = [for (_ in sections) []];
		var total = 0;
		var ok = true;
		scan(jsonPath, null, (secNum, text) -> {
			if (!ok) return;
			var f = text.split(',');
			var sec:Dynamic = sections[secNum];
			var time = Std.parseFloat(f[0]);
			var lane = Std.int(Std.parseFloat(f[1]));
			var hold = f.length > 2 ? Std.parseFloat(f[2]) : 0.0;
			var type = f.length > 3 ? StringTools.trim(f[3]) : '';
			if (lane < 0 || lane > 7 || (type != '' && type != '0' && type != '""' && type != 'null')
				|| !(time >= 0 && time < 2000000)) {
				ok = false;
				return;
			}
			total++;
			// holds ficam no json leve, a engine ja sabe carregar
			if (hold > 0) {
				holds[secNum].push(haxe.Json.parse('[' + text + ']'));
				return;
			}
			if (sec.gfSection == true || sec.altAnim == true) {
				ok = false;
				return;
			}
			if (old) {
				var mustHit = (lane < 4) == (sec.mustHitSection == true);
				lane = (lane % 4) + (mustHit ? 0 : 4);
			}
			var tick = Math.round(time / UNIT);
			var n = lanes[lane].get(tick);
			lanes[lane].set(tick, n == null ? 1 : n + 1);
		});
		if (!ok || total == 0) {
			FileSystem.deleteFile(tmp);
			return;
		}

		// quebra cada lane em blocos de 1 batida e guarda cada padrao uma vez
		var blockTicks = Math.round(60000 / song.bpm / UNIT);
		var known = new Map<String, Int>();
		var patterns:Array<Array<Int>> = [];
		var refs:Array<Array<Int>> = []; // bloco, lane, padrao
		for (lane in 0...8) {
			var map = lanes[lane];
			var ticks = [for (k in map.keys()) k];
			ticks.sort((a, b) -> a - b);
			var i = 0;
			while (i < ticks.length) {
				var block = Std.int(ticks[i] / blockTicks);
				var prev = block * blockTicks;
				var recs:Array<Int> = []; // delta, pilha, repeticoes
				while (i < ticks.length && Std.int(ticks[i] / blockTicks) == block) {
					var delta = ticks[i] - prev;
					var stack:Int = map.get(ticks[i]);
					var n = recs.length;
					if (n > 0 && delta > 0 && recs[n - 3] == delta && recs[n - 2] == stack) recs[n - 1]++;
					else {
						recs.push(delta);
						recs.push(stack);
						recs.push(0);
					}
					prev = ticks[i];
					i++;
				}
				var key = recs.join(',');
				var id = known.get(key);
				if (id == null) {
					id = patterns.length;
					known.set(key, id);
					patterns.push(recs);
				}
				refs.push([block, lane, id]);
			}
		}
		refs.sort((a, b) -> a[0] - b[0]);

		var data = new BytesOutput();
		data.writeDouble(UNIT);
		writeVar(data, blockTicks);
		writeVar(data, patterns.length);
		for (r in patterns) {
			writeVar(data, Std.int(r.length / 3));
			for (v in r) writeVar(data, v);
		}
		writeVar(data, refs.length);
		var last = 0;
		for (r in refs) {
			writeVar(data, r[0] - last);
			writeVar(data, r[1]);
			writeVar(data, r[2]);
			last = r[0];
		}

		for (s in 0...sections.length) sections[s].sectionNotes = holds[s];
		File.saveContent(tmp, haxe.Json.stringify(root));

		var file = new BytesOutput();
		file.writeString('AEX3');
		file.write(haxe.zip.Compress.run(data.getBytes(), 9));
		File.saveBytes(aex + '.tmp', file.getBytes());

		FileSystem.rename(jsonPath, bak);
		FileSystem.rename(tmp, jsonPath);
		FileSystem.rename(aex + '.tmp', aex);
	}

	// copy recebe tudo menos o conteudo dos sectionNotes; note recebe cada nota
	static function scan(path:String, copy:Int->Void, note:Int->String->Void):Void
	{
		input = File.read(path, true);
		buf = Bytes.alloc(65536);
		len = pos = 0;
		var section = 0;
		var key = new StringBuf();
		var inString = false;
		var found = false;
		var c = next();
		while (c != -1) {
			if (copy != null) copy(c);
			if (inString) {
				if (c == '\\'.code) {
					var e = next();
					if (copy != null) copy(e);
				} else if (c == '"'.code) {
					inString = false;
					if (key.toString() == 'sectionNotes') found = true;
				} else if (key.length < 16) key.addChar(c);
			} else if (c == '"'.code) {
				inString = true;
				key = new StringBuf();
				found = false;
			} else if (c == '['.code && found) {
				found = false;
				readNotes(section++, note);
				if (copy != null) copy(']'.code);
			}
			c = next();
		}
		input.close();
		input = null;
		buf = null;
	}

	static function readNotes(section:Int, note:Int->String->Void):Void
	{
		var depth = 0;
		var text = new StringBuf();
		while (true) {
			var c = next();
			if (c == -1) throw 'JSON incompleto';
			if (c == '['.code) {
				if (depth++ == 0) {
					text = new StringBuf();
					continue;
				}
			} else if (c == ']'.code) {
				if (depth == 0) return;
				if (--depth == 0) {
					if (note != null) note(section, text.toString());
					continue;
				}
			}
			if (depth > 0) text.addChar(c);
		}
	}

	static function next():Int
	{
		if (pos >= len) {
			pos = 0;
			len = try input.readBytes(buf, 0, buf.length) catch (e:haxe.io.Eof) 0;
			if (len == 0) return -1;
		}
		return buf.get(pos++);
	}

	static function writeVar(o:BytesOutput, v:Int):Void
	{
		while (v > 127) {
			o.writeByte((v & 127) | 128);
			v >>>= 7;
		}
		o.writeByte(v);
	}
}
