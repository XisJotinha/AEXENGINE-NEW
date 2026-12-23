package options;

import backend.WeekData;
import backend.Highscore;
import backend.Song;
import backend.Difficulty;
import backend.Mods;
import states.PlayState;
import states.LoadingState;

/** Painel "Escolha uma música para a rendering Mode." */
class RenderPickerSubState extends MusicBeatSubstate
{
	var songs:Array<{name:String, week:Int, folder:String}> = [];
	var selected:Int = 0;
	var difficulty:Int = 0;
	var songText:FlxText;
	var diffText:FlxText;
	var modText:FlxText;
	var buttons:Array<FlxText> = [];
	var ready:Bool = false;

	public function new()
	{
		super();
		WeekData.reloadWeekFiles(false);
		for (i in 0...WeekData.weeksList.length)
		{
			var week:WeekData = WeekData.weeksLoaded.get(WeekData.weeksList[i]);
			WeekData.setDirectoryFromWeek(week);
			for (song in week.songs)
				songs.push({name: song[0], week: i, folder: Mods.currentModDirectory ?? ''});
		}

		var shade:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xAA000000);
		var box:FlxSprite = new FlxSprite(190, 60).makeGraphic(900, 600, 0xFF5A5A5A);
		add(shade);
		add(box);
		label(90, 40, 'Escolha uma música para a rendering Mode.', 34);
		songText = label(250, 44, '', 44);
		diffText = label(340, 30, '', 30);
		modText = label(600, 30, '', 30);
		button(220, 250, '<', 80);
		button(1000, 250, '>', 80);
		button(480, 420, 'DIFICULDADE', 320);
		button(240, 510, 'CANCELAR', 300);
		button(740, 510, 'RENDERIZAR', 300);

		change(0);
		cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];
		for (member in members)
			if (member != null) cast(member, FlxSprite).scrollFactor.set();
	}

	function label(y:Float, height:Int, text:String, size:Int):FlxText
	{
		var item:FlxText = new FlxText(190, y, 900, text, size);
		item.alignment = CENTER;
		add(item);
		return item;
	}

	function button(x:Float, y:Float, text:String, width:Int)
	{
		var item:FlxText = new FlxText(x, y, width, text, 36);
		item.alignment = CENTER;
		item.color = 0xFFFFFF55;
		buttons.push(item);
		add(item);
	}

	function change(delta:Int)
	{
		if (songs.length < 1) return;
		selected = FlxMath.wrap(selected + delta, 0, songs.length - 1);
		Mods.currentModDirectory = songs[selected].folder;
		PlayState.storyWeek = songs[selected].week;
		Difficulty.loadFromWeek();
		difficulty = Std.int(Math.max(0, Difficulty.list.indexOf(Difficulty.getDefault())));
		songText.text = songs[selected].name;
		modText.text = 'MOD: ' + (songs[selected].folder == '' ? 'Base Game' : songs[selected].folder);
		diffText.text = Difficulty.list[difficulty];
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!ready)
		{
			ready = true;
			return;
		}

		var tapped:Int = -1;
		for (touch in FlxG.touches.justStarted())
			for (i in 0...buttons.length)
				if (touch.overlaps(buttons[i], cameras[0])) tapped = i;

		if (tapped == 0 || controls.UI_LEFT_P) change(-1);
		else if (tapped == 1 || controls.UI_RIGHT_P) change(1);
		else if (tapped == 2 || controls.UI_DOWN_P)
		{
			difficulty = FlxMath.wrap(difficulty + 1, 0, Difficulty.list.length - 1);
			diffText.text = Difficulty.list[difficulty];
		}
		else if (tapped == 3 || controls.BACK)
		{
			ClientPrefs.data.ffmpegMode = false;
			close();
		}
		else if (tapped == 4 || controls.ACCEPT) start();
	}

	function start()
	{
		if (songs.length < 1) return;
		var name:String = Paths.formatToSongPath(songs[selected].name);
		try
		{
			Song.loadFromJson(Highscore.formatSong(name, difficulty), false, name);
		}
		catch (e:haxe.Exception)
		{
			modText.text = 'Erro no chart: ' + e.message;
			return;
		}
		PlayState.isStoryMode = false;
		PlayState.storyDifficulty = difficulty;
		LoadingState.prepareToSong();
		LoadingState.loadAndSwitchState(new PlayState());
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
	}
}
