package backend;

import haxe.io.BytesInput;
import backend.Song.SwagSong;

// reads a .aex and turns each repetition into one note with cmpSpam
class AexFile
{
	static inline var MAGIC:Int = 0x31584541; // "AEX1"

	public static function addTo(song:SwagSong, path:String):Void
	{
		var i = new BytesInput(sys.io.File.getBytes(path));
		if (i.readInt32() != MAGIC) throw path + ' is not a .aex';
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
