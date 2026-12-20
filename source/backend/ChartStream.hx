package backend;

#if sys
import haxe.Json;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Eof;
import sys.io.File;
import sys.io.FileInput;

/**
 * ChartStream — AEX Engine
 * Lê um chart JSON gigante aos pedaços, uma seção por vez,
 * sem carregar o arquivo inteiro na RAM (nem fazer Json.parse do arquivo todo).
 *
 * Uso:
 *   var s = new ChartStream(path);
 *   if (s.seekToArray("notes")) {
 *       while (true) {
 *           var section = s.nextElement(); // um {sectionNotes:[...], mustHitSection:..}
 *           if (section == null) break;
 *           processSection(section);
 *       }
 *   }
 *   s.close();
 */
class ChartStream
{
	var input:FileInput;
	var buf:Bytes;
	var len:Int = 0;
	var pos:Int = 0;
	var eof:Bool = false;

	public function new(path:String, chunkBytes:Int = 8 * 1024 * 1024)
	{
		input = File.read(path, true);
		buf = Bytes.alloc(chunkBytes);
	}

	public function close():Void
	{
		if (input != null)
			input.close();
		input = null;
		buf = null;
	}

	/** Próximo byte do arquivo, ou -1 no fim. Recarrega o buffer por pedaços. */
	inline function next():Int
	{
		if (pos >= len)
		{
			if (eof)
				return -1;
			try
			{
				len = input.readBytes(buf, 0, buf.length);
				pos = 0;
			}
			catch (e:Eof)
			{
				eof = true;
				return -1;
			}
			if (len <= 0)
			{
				eof = true;
				return -1;
			}
		}
		return buf.get(pos++);
	}

	/** Anda até o início do array do campo `key` (ex.: "notes"). */
	public function seekToArray(key:String):Bool
	{
		var pat = '"' + key + '"';
		var idx = 0;
		var c:Int;

		while ((c = next()) != -1)
		{
			if (c == pat.charCodeAt(idx))
			{
				idx++;
				if (idx == pat.length)
				{
					// espera ':' e depois '['
					var d = skipSpaces();
					if (d != ':'.code)
					{
						idx = 0;
						continue;
					}
					d = skipSpaces();
					if (d == '['.code)
						return true;
					idx = 0;
				}
			}
			else
				idx = (c == '"'.code) ? 1 : 0;
		}
		return false;
	}

	/** Próximo objeto {...} do array atual, já convertido. null quando acabar. */
	public function nextElement():Dynamic
	{
		var c = skipSpaces();
		while (c == ','.code)
			c = skipSpaces();

		if (c == -1 || c == ']'.code)
			return null;
		if (c != '{'.code)
			return null;

		var out = new BytesBuffer();
		out.addByte(c);
		var depth = 1;
		var inStr = false;
		var esc = false;

		while (depth > 0)
		{
			c = next();
			if (c == -1)
				return null;
			out.addByte(c);

			if (inStr)
			{
				if (esc)
					esc = false;
				else if (c == '\\'.code)
					esc = true;
				else if (c == '"'.code)
					inStr = false;
			}
			else if (c == '"'.code)
				inStr = true;
			else if (c == '{'.code)
				depth++;
			else if (c == '}'.code)
				depth--;
		}

		return Json.parse(out.getBytes().toString());
	}

	function skipSpaces():Int
	{
		var c:Int;
		do
		{
			c = next();
		}
		while (c == ' '.code || c == '\n'.code || c == '\r'.code || c == '\t'.code);
		return c;
	}
}
#end
