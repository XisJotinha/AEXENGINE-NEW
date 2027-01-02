package options;

import objects.Character;
import flixel.group.FlxGroup;
import flixel.util.FlxGradient;
import sys.FileSystem;
import sys.io.File;

// Lê data/playables.txt dos mods globais (um personagem por linha)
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
	var backText:FlxText;
	var oldMod:String;

	override function create()
	{
		super.create();
		oldMod = Mods.currentModDirectory;

		for (mod in Mods.getGlobalMods())
		{
			var path = Paths.mods(mod + '/data/playables.txt');
			if (!FileSystem.exists(path)) continue;
			for (line in File.getContent(path).split('\n'))
			{
				var name = StringTools.trim(line);
				if (name == '') continue;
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
		label(FlxG.height - 45, '<  toque nos lados  |  no meio para escolher  >', 18);
		backText = new FlxText(20, 20, 0, 'VOLTAR', 28);
		add(backText);

		cur = Std.int(Math.max(0, names.indexOf(ClientPrefs.data.playableChar)));
		forEach(function(obj) if (Std.isOfType(obj, FlxSprite)) cast(obj, FlxSprite).scrollFactor.set());
		cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];
		showChar();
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
		modText.text = name == '' ? '' : 'NOME DO MOD: ' + mods[cur];
		if (name == '') return;

		Mods.currentModDirectory = mods[cur];
		char = new Character(0, 0, name, true);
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

		if (controls.UI_LEFT_P) move(-1);
		if (controls.UI_RIGHT_P) move(1);
		if (controls.BACK) { close(); return; }
		if (controls.ACCEPT) { choose(); return; }

		for (touch in FlxG.touches.justStarted())
		{
			if (touch.overlaps(backText, cameras[0])) { close(); return; }
			var x = touch.getScreenPosition(cameras[0]).x;
			if (x < FlxG.width / 3) move(-1);
			else if (x > FlxG.width * 2 / 3) move(1);
			else { choose(); return; }
		}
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
		close();
	}
}
