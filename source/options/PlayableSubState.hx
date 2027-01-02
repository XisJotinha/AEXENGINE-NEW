package options;

// Lê data/playables.txt (um nome de personagem por linha)
class PlayableSubState extends MusicBeatSubstate
{
	var names:Array<String> = [''];
	var labels:Array<FlxText> = [];
	var cur:Int = 0;

	override function create()
	{
		super.create();

		for (name in Mods.mergeAllTextsNamed('data/playables.txt'))
			names.push(name);

		var bg = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		bg.alpha = 0.85;
		bg.scrollFactor.set();
		add(bg);

		// o último item (null) é o "Voltar"
		names.push(null);
		for (name in names)
		{
			var text = name == null ? 'VOLTAR' : (name == '' ? 'Padrão da música' : name);
			var label = new FlxText(0, 0, FlxG.width, text, 40);
			label.alignment = CENTER;
			label.scrollFactor.set();
			labels.push(label);
			add(label);
		}

		cur = Std.int(Math.max(0, names.indexOf(ClientPrefs.data.playableChar)));
		cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];
		refresh();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (controls.UI_UP_P) move(-1);
		if (controls.UI_DOWN_P) move(1);
		if (controls.BACK) { close(); return; }
		if (controls.ACCEPT) { choose(); return; }

		// toque: 1º toque seleciona, 2º confirma
		for (touch in FlxG.touches.justStarted())
			for (i in 0...labels.length)
				if (touch.overlaps(labels[i], cameras[0]))
				{
					if (i == cur) choose();
					else { cur = i; refresh(); }
					return;
				}
	}

	function move(change:Int)
	{
		cur = (cur + change + names.length) % names.length;
		FlxG.sound.play(Paths.sound('scrollMenu'));
		refresh();
	}

	function refresh()
	{
		for (i in 0...labels.length)
		{
			labels[i].y = FlxG.height / 2 - 24 + (i - cur) * 70;
			labels[i].color = i == cur ? FlxColor.YELLOW : FlxColor.WHITE;
		}
	}

	function choose()
	{
		if (names[cur] != null)
		{
			ClientPrefs.data.playableChar = names[cur];
			ClientPrefs.saveSettings();
			FlxG.sound.play(Paths.sound('confirmMenu'));
		}
		close();
	}
}
