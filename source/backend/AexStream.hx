package backend;

import haxe.io.BytesInput;
import objects.Note.CastNote;
import states.PlayState;

// AEX3: cada padrao fica uma vez na memoria; os blocos sao montados durante a musica
class AexStream
{
	public static var active:Bool = false;

	static inline var AHEAD:Float = 500; // ms minimos ja montados
	static inline var CHUNK:Float = 1000; // ms montados por vez

	static var unit:Float;
	static var blockTicks:Int;
	static var patterns:Array<Array<Int>> = [];
	static var blocks:Array<Int> = [];
	static var lanes:Array<Int> = [];
	static var ids:Array<Int> = [];
	static var next:Int = 0;

	public static function load(raw:haxe.io.Bytes):Void
	{
		var i = new BytesInput(haxe.zip.Uncompress.run(raw.sub(4, raw.length - 4)));
		unit = i.readDouble();
		blockTicks = readVar(i);
		patterns = [for (_ in 0...readVar(i)) [for (_ in 0...readVar(i) * 3) readVar(i)]];
		blocks = [];
		lanes = [];
		ids = [];
		var block = 0;
		for (_ in 0...readVar(i)) {
			block += readVar(i);
			blocks.push(block);
			lanes.push(readVar(i));
			ids.push(readVar(i));
		}
		next = 0;
		active = true;
	}

	public static function reset():Void
		next = 0;

	public static function clear():Void
	{
		active = false;
		patterns = [];
		blocks = [];
		lanes = [];
		ids = [];
		next = 0;
	}

	static inline function time(k:Int):Float
		return 1.0 * blocks[k] * blockTicks * unit;

	// solta as notas ja usadas e monta os proximos blocos; devolve o novo currentId
	public static function feed(pos:Float, currentId:Int):Int
	{
		if (next >= blocks.length || time(next) > pos + AHEAD) return currentId;
		var list:Array<CastNote> = PlayState.unspawnNotes.slice(currentId);
		var limit = pos + CHUNK;
		// na primeira vez garante pelo menos um bloco, mesmo com a musica comecando em silencio
		while (next < blocks.length && (time(next) <= limit || list.length == 0)) {
			var lane = lanes[next]; // psych_v1: 0-3 jogador, 4-7 oponente
			var data = (lane % 4) | (lane < 4 ? 1 << 8 : 0);
			var p = patterns[ids[next]];
			var tick:Float = 1.0 * blocks[next] * blockTicks;
			var j = 0;
			while (j < p.length) {
				for (r in 0...p[j + 2] + 1) {
					tick += p[j];
					var note:CastNote = {strumTime: tick * unit, noteData: data};
					note.density = p[j + 1];
					list.push(note);
				}
				j += 3;
			}
			next++;
		}
		haxe.ds.ArraySort.sort(list, (a, b) -> a.strumTime < b.strumTime ? -1 : (a.strumTime > b.strumTime ? 1 : 0));
		PlayState.unspawnNotes = list;
		return 0;
	}

	static function readVar(i:BytesInput):Int
	{
		var v = 0, shift = 0, b = 0;
		do {
			b = i.readByte();
			v |= (b & 127) << shift;
			shift += 7;
		} while (b > 127);
		return v;
	}
}
