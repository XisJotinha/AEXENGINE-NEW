package backend;

import haxe.io.BytesInput;
import backend.Song.SwagSong;

// reads a .aex and turns each repetition into one note with cmpSpam
class AexFile
{
	static inline var MAGIC:Int = 0x31584541; // "AEX1"
	static inline var MAGIC2:Int = 0x32584541; // "AEX2"

	public static function addTo(song:SwagSong, path:String):Void
	{
		var i = new BytesInput(sys.io.File.getBytes(path));
		var magic:Int = i.readInt32();
		if (magic == 0x33584541) { AexStream.load(sys.io.File.getBytes(path)); return; } // "AEX3"
		if (magic == MAGIC2) { addV2(song, path); return; }
		if (magic != MAGIC) throw path + ' is not a .aex';
		var keys:Int = i.readInt32();
		if (keys != 4) throw 'only 4k .aex for now: ' + path;
		var bpm:Float = i.readDouble();
		i.readDouble(); // speed: the json's one is used
		var runCount:Int = i.readInt32();
		var noteCount:Int = i.readInt32();

		var list:Array<Dynamic> = [];
		for (_ in 0...runCount) {
			var start = i.readDouble();
			var interval = i.readDouble();
			var count = i.readDouble();
			var length = i.readDouble(); // holds in runs are not supported here
			var lanes = [for (_ in 0...i.readByte()) i.readByte()];
			if (!(interval > 0)) continue;
			var size:Int = lanes.length;
			for (j in 0...size) {
				if (j >= count) break;
				var reps:Float = Math.ffloor((count - 1 - j) / size) + 1;
				var step:Float = interval * size;
				var density:Float = (15000 / bpm) / step;
				var spam:Array<Float> = [reps - 1, density, step];
				var note:Array<Dynamic> = [start + j * interval, chartLane(lanes[j]), 0, spam];
				list.push(note);
			}
		}
		for (_ in 0...noteCount) {
			var time = i.readDouble();
			var length = i.readFloat();
			var note:Array<Dynamic> = [time, chartLane(i.readByte()), length];
			list.push(note);
		}

		append(song, list);
	}

	static function addV2(song:SwagSong, path:String):Void
	{
		var raw = sys.io.File.getBytes(path);
		var i = new BytesInput(haxe.zip.Uncompress.run(raw.sub(4, raw.length - 4)));
		var bpm:Float = i.readDouble();
		var unit:Float = i.readDouble();
		var list:Array<Dynamic> = [];
		for (lane in 0...8) {
			var tick:Float = 0;
			for (_ in 0...readVar(i)) {
				var delta:Int = readVar(i);
				var stack:Int = readVar(i);
				var rep:Int = readVar(i);
				tick += delta;
				var time:Float = tick * unit;
				var note:Array<Dynamic> = [time, chartLane(lane), 0];
				var step:Float = delta * unit;
				note.push(rep > 0 ? ([rep, (15000 / bpm) / step, step] : Array<Float>) : null);
				note.push(stack * 1.0); // notas empilhadas = density
				note.push(true); // marca que veio do .aex
				list.push(note);
				tick += 1.0 * delta * rep;
			}
		}
		for (_ in 0...readVar(i)) {
			var time = i.readDouble();
			var length = i.readFloat();
			var note:Array<Dynamic> = [time, chartLane(i.readByte()), length];
			list.push(note);
		}
		append(song, list);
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

	static function append(song:SwagSong, list:Array<Dynamic>):Void
	{
		if (song.notes == null) song.notes = [];
		if (song.notes.length == 0) {
			var section:Dynamic = {sectionNotes: [], mustHitSection: true, gfSection: false, altAnim: false, sectionBeats: 4};
			song.notes.push(cast section);
		}
		for (n in list) song.notes[0].sectionNotes.push(n);
	}

	// in the file 0-3 is the opponent and 4-7 the player, psych_v1 is the other way around
	static inline function chartLane(lane:Int):Int
		return (lane + 4) % 8;
}
