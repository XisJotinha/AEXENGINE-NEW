package options;

import objects.Character;
import flixel.group.FlxGroup;
import flixel.util.FlxGradient;
import sys.FileSystem;

// Lista os personagens de todos os mods ativados
class PlayableSubState extends MusicBeatSubstate
{
	var names:Array<String> = [''];
	var mods:Array<String> = [''];
	var cur:Int = 0;
	var wait:Float = 0.5; // ignora o toque que abriu o menu

	var char:Character;
	var preview:FlxGroup;
	var nameText:FlxText;
	var modText:FlxText;
	var oldMod:String;

	override function create()
	{
		super.create();
		oldMod = Mods.currentModDirectory;

		for (mod in Mods.parseList().enabled)
		{
			// todo .json em characters/ vira um personagem jogável
			var folder = Paths.mods(mod + '/characters');
			if (!FileSystem.exists(folder) || !FileSystem.isDirectory(folder)) continue;

			var files = FileSystem.readDirectory(folder);
			files.sort(function(x, y) return x < y ? -1 : (x > y ? 1 : 0));
			for (file in files)
			{
				if (!StringTools.endsWith(file, '.json')) continue;
				var name = file.substr(0, file.length - 5);
				if (names.contains(name)) continue;
				names.push(name);
				mods.push(mod);
			}
		}

		add(FlxGradient.createGradientFlxSprite(FlxG.width, FlxG.height, [0xFF001A00, 0xFF00A000], 1, 0));
		band(0, 130);
		band(FlxG.height - 190, 190);

		preview = new FlxGroup();
		add(preview);

		label(35, 'Escolha seu personagem ;).', 48);
		nameText = label(FlxG.height - 160, '', 44);
		modText = label(FlxG.height - 90, '', 24);
		label(FlxG.height - 45, 'setas: trocar  |  A: escolher  |  B: sair', 18);

		cur = Std.int(Math.max(0, names.indexOf(ClientPrefs.data.playableChar)));
		forEach(function(obj) if (Std.isOfType(obj, FlxSprite)) cast(obj, FlxSprite).scrollFactor.set());
		cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];
		showChar();

		#if TOUCH_CONTROLS_ALLOWED
		addTouchPad('LEFT_RIGHT', 'A_B');
		addTouchPadCamera();
		#end
	}

	function band(y:Float, h:Int)
	{
		var spr = new FlxSprite(0, y).makeGraphic(FlxG.width, h, FlxColor.BLACK);
		spr.alpha = 0.5;
		add(spr);
	}

	function label(y:Float, text:String, size:Int):FlxText
	{
		var txt = new FlxText(0, y, FlxG.width, text, size);
		txt.alignment = CENTER;
		add(txt);
		return txt;
	}

	// personagem feito pra oponente: troca esquerda/direita e espelha os offsets.
	// Nomes começando com "bf" ou terminando em "-player" já são de player.
	public static function mirrorForPlayer(char:Character, name:String)
	{
		var low = name.toLowerCase();
		if (StringTools.startsWith(low, 'bf') || StringTools.endsWith(low, '-player')) return;

		for (anim in [for (key in char.animOffsets.keys()) if (StringTools.startsWith(key, 'singLEFT')) key])
		{
			var other = 'singRIGHT' + anim.substr(8);
			var a = char.animation.getByName(anim);
			var b = char.animation.getByName(other);
			if (a == null || b == null) continue;

			var frames = a.frames;
			a.frames = b.frames;
			b.frames = frames;

			var offset = char.animOffsets.get(anim);
			char.animOffsets.set(anim, char.animOffsets.get(other));
			char.animOffsets.set(other, offset);
		}

		var idle = char.animOffsets.exists('idle') ? 'idle' : 'danceLeft';
		var base = char.animation.getByName(idle);
		if (base == null || !char.animOffsets.exists(idle)) return;

		var baseX:Float = char.animOffsets.get(idle)[0];
		var baseW:Float = char.frames.frames[base.frames[0]].sourceSize.x;
		for (key in [for (k in char.animOffsets.keys()) k])
		{
			var a = char.animation.getByName(key);
			if (a == null) continue;
			var off = char.animOffsets.get(key);
			var w:Float = char.frames.frames[a.frames[0]].sourceSize.x;
			char.animOffsets.set(key, [baseX + (w - baseW) * char.scale.x - (off[0] - baseX), off[1]]);
		}
		char.dance();
	}

	function showChar()
	{
		if (char != null)
		{
			preview.remove(char, true);
			char.destroy();
			char = null;
		}

		var name = names[cur];
		nameText.text = name == '' ? 'Padrão da música' : name;
		if (name == ClientPrefs.data.playableChar) nameText.text += ' (escolhido)';
		modText.text = name == '' ? '' : 'NOME DO MOD: ' + mods[cur];
		if (name == '') return;

		Mods.currentModDirectory = mods[cur];
		if (!Mods.getGlobalMods().contains(mods[cur])) Mods.getGlobalMods().push(mods[cur]);
		char = new Character(0, 0, name, true);
		mirrorForPlayer(char, name);
		var s = (FlxG.height - 360) / char.height;
		char.scale.set(char.scale.x * s, char.scale.y * s);
		char.updateHitbox();
		char.screenCenter();
		char.scrollFactor.set();
		preview.add(char);
		Mods.currentModDirectory = oldMod;
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (wait > 0) { wait -= elapsed; return; }

		// só o B fecha o menu
		if (controls.BACK)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			close();
			return;
		}
		if (controls.UI_LEFT_P) move(-1);
		if (controls.UI_RIGHT_P) move(1);
		if (controls.ACCEPT) choose();
	}

	function move(change:Int)
	{
		cur = (cur + change + names.length) % names.length;
		FlxG.sound.play(Paths.sound('scrollMenu'));
		showChar();
	}

	function choose()
	{
		ClientPrefs.data.playableChar = names[cur];
		ClientPrefs.saveSettings();
		FlxG.sound.play(Paths.sound('confirmMenu'));
		showChar();
	}
}
