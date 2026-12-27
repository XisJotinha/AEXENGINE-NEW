package backend;

import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.ds.IntMap;
import sys.FileSystem;
import sys.io.File;
import sys.io.FileInput;

// Roda ANTES de carregar: chart com 100 MB+ (testar ate 650 MB) vira .aex + .json leve, original em .json.bak.
// Le o arquivo em pedacos de 64 KB, sem colocar o JSON inteiro na memoria.
class AexConverter
{
	static inline var LIMIT:Float = 100 * 1024 * 1024;
	static inline var UNIT:Float = 1 / 1024; // ms
	static inline var LOTE:Int = 500000; // limita a RAM em chart gigante

	static var input:FileInput;
	static var buf:Bytes;
	static var len:Int = 0;
	static var pos:Int = 0;

	static var out:sys.io.FileOutput; // copia sem as notas, gravada em blocos
	static var wb:Bytes;
	static var wn:Int = 0;

	static var nb:Bytes; // texto da nota atual, reaproveitado
	static var nl:Int = 0;
	static var p:Int = 0;

	public static function prepare(jsonPath:String):Void
	{
		var base = haxe.io.Path.withoutExtension(jsonPath);
		var aex = base + '.aex';
		var bak = jsonPath + '.bak';
		var log = base + '.aex-motivo.txt';

		recover(jsonPath, aex, bak);
		if (!FileSystem.exists(jsonPath) || FileSystem.exists(aex) || FileSystem.exists(bak)) return;
		if (FileSystem.stat(jsonPath).size < LIMIT) return;

		var motivo:String = null;
		try motivo = convert(jsonPath, aex, bak)
		catch (e:Dynamic) motivo = 'Erro na conversao: ' + e;

		// fecha e limpa o que sobrou, com erro ou sem
		if (input != null) input.close();
		if (out != null) out.close();
		input = null;
		out = null;
		buf = wb = nb = null;
		recover(jsonPath, aex, bak);
		for (f in [jsonPath + '.tmp', aex + '.tmp'])
			if (FileSystem.exists(f)) FileSystem.deleteFile(f);

		if (motivo != null)
		{
			trace('AEX: ' + motivo);
			File.saveContent(log, motivo);
		}
		else if (FileSystem.exists(log)) FileSystem.deleteFile(log);
	}

	// se o jogo fechou no meio da troca de nomes, devolve o original
	static function recover(jsonPath:String, aex:String, bak:String):Void
	{
		if (!FileSystem.exists(bak) || FileSystem.exists(aex)) return;
		if (FileSystem.exists(jsonPath))
		{
			if (!FileSystem.exists(aex + '.tmp')) return;
			FileSystem.deleteFile(jsonPath);
		}
		FileSystem.rename(bak, jsonPath);
	}

	// devolve null se deu certo, ou o motivo de nao ter convertido
	static function convert(jsonPath:String, aex:String, bak:String):String
	{
		var tmp = jsonPath + '.tmp';

		// passada 1: copia o JSON sem as notas
		out = File.write(tmp, true);
		wb = Bytes.alloc(65536);
		wn = 0;
		nb = Bytes.alloc(4096);
		scan(jsonPath, null);
		out.writeFullBytes(wb, 0, wn);
		out.close();
		out = null;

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
		var erro:String = null;
		// quebra cada lane em blocos de 1 batida e guarda cada padrao uma vez
		var blockTicks = Math.round(60000 / song.bpm / UNIT);
		var known = new Map<String, Int>();
		var patterns:Array<Array<Int>> = [];
		var refs:Array<Array<Int>> = []; // bloco, lane, padrao
		var guardados = 0; // instantes diferentes ainda na memoria

		// transforma em padroes o que esta na memoria e libera espaco
		function despejar():Void {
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
				lanes[lane] = new IntMap<Int>();
			}
			guardados = 0;
		}

		scan(jsonPath, secNum -> {
			if (erro != null) return;
			var sec:Dynamic = sections[secNum];
			p = 0;
			var time = field();
			var coluna = field();
			var hold = p < nl ? field() : 0.0;
			if (!(coluna >= 0 && coluna < 8)) erro = 'Coluna invalida ou evento na secao ' + secNum;
			else if (p < nl && !typeOk()) erro = 'Nota com tipo especial na secao ' + secNum;
			else if (!(time >= 0 && time < 2000000)) erro = 'Tempo invalido na secao ' + secNum;
			if (erro != null) return;
			var lane = Std.int(coluna);
			total++;
			// holds ficam no json leve, a engine ja sabe carregar
			if (hold > 0) {
				holds[secNum].push(haxe.Json.parse('[' + nb.getString(0, nl) + ']'));
				return;
			}
			if (sec.gfSection == true || sec.altAnim == true) {
				erro = 'Secao ' + secNum + ' usa gfSection ou altAnim';
				return;
			}
			if (old) {
				var mustHit = (lane < 4) == (sec.mustHitSection == true);
				lane = (lane % 4) + (mustHit ? 0 : 4);
			}
			var tick = Math.round(time / UNIT);
			var n = lanes[lane].get(tick);
			lanes[lane].set(tick, n == null ? 1 : n + 1);
			if (n == null && ++guardados >= LOTE) despejar();
		});
		if (erro != null) return erro;
		if (total == 0) return 'Nenhuma nota encontrada';

		despejar(); // o que sobrou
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
		return null;
	}

	// com "out" aberto copia tudo menos as notas; note recebe cada nota em nb
	static function scan(path:String, note:Int->Void):Void
	{
		input = File.read(path, true);
		buf = Bytes.alloc(65536);
		len = pos = 0;
		var copiar = out != null;
		var section = 0;
		var k = 0; // letras de "sectionNotes" que ja bateram
		var inString = false;
		var found = false;
		var c = next();
		while (c != -1) {
			if (copiar) put(c);
			if (inString) {
				if (c == '\\'.code) {
					var e = next();
					if (copiar) put(e);
					k = -1;
				} else if (c == '"'.code) {
					inString = false;
					if (k == 12) found = true;
				} else if (k >= 0) {
					k = (k < 12 && c == StringTools.fastCodeAt('sectionNotes', k)) ? k + 1 : -1;
				}
			} else if (c == '"'.code) {
				inString = true;
				k = 0;
				found = false;
			} else if (c == '['.code && found) {
				found = false;
				readNotes(section++, note);
				if (copiar) put(']'.code);
			}
			c = next();
		}
		input.close();
		input = null;
	}

	static function readNotes(section:Int, note:Int->Void):Void
	{
		var depth = 0;
		while (true) {
			var c = next();
			if (c == -1) throw 'JSON incompleto';
			if (c == '['.code) {
				if (depth++ == 0) {
					nl = 0;
					continue;
				}
			} else if (c == ']'.code) {
				if (depth == 0) return;
				if (--depth == 0) {
					if (note != null) note(section);
					continue;
				}
			}
			if (depth > 0 && note != null) {
				if (nl >= nb.length) throw 'Nota grande demais';
				nb.set(nl++, c);
			}
		}
	}

	// le um numero direto dos bytes, sem criar String para cada nota
	static function field():Float
	{
		while (p < nl && nb.get(p) <= 32) p++;
		var neg = p < nl && nb.get(p) == '-'.code;
		if (neg) p++;
		var v = 0.0;
		var div = 1.0;
		var any = false;
		var frac = false;
		while (p < nl) {
			var c = nb.get(p);
			if (c >= '0'.code && c <= '9'.code) {
				v = v * 10 + (c - '0'.code);
				if (frac) div *= 10;
				any = true;
			} else if (c == '.'.code && !frac) frac = true;
			else break;
			p++;
		}
		v /= div;
		if (p < nl && (nb.get(p) == 'e'.code || nb.get(p) == 'E'.code)) {
			p++;
			var sinal = 1;
			if (p < nl && (nb.get(p) == '-'.code || nb.get(p) == '+'.code))
				if (nb.get(p++) == '-'.code) sinal = -1;
			var exp = 0;
			while (p < nl && nb.get(p) >= '0'.code && nb.get(p) <= '9'.code) exp = exp * 10 + (nb.get(p++) - '0'.code);
			v *= Math.pow(10, sinal * exp);
		}
		while (p < nl && nb.get(p) != ','.code) p++;
		if (p < nl) p++;
		return !any ? Math.NaN : (neg ? -v : v);
	}

	// tipo vazio, 0, "" ou null = nota normal
	static function typeOk():Bool
	{
		var a = p;
		var b = p;
		while (b < nl && nb.get(b) != ','.code) b++;
		while (a < b && nb.get(a) <= 32) a++;
		while (b > a && nb.get(b - 1) <= 32) b--;
		if (a == b) return true;
		var t = nb.getString(a, b - a);
		return t == '0' || t == '""' || t == 'null';
	}

	static function put(c:Int):Void
	{
		wb.set(wn++, c);
		if (wn == wb.length) {
			out.writeFullBytes(wb, 0, wn);
			wn = 0;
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
