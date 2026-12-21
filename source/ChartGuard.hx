package;

import flixel.FlxG;
import backend.ClientPrefs;
import openfl.system.System;

/**
 * ChartGuard - anti-crash por RAM + perfil por chart.
 * Independente da engine: só usa FlxG.save e System.totalMemory.
 */
class ChartGuard
{
	// Configs (ligue nas opções do jogo se quiser)
	public static var enabled:Bool = true;
	public static var userMaxNotes:Int = 500; // MAX normal
	public static var liteMaxNotes:Int = 150; // MAX no modo leve
	public static var ramLimitMB:Float = 900; // passou disso = modo leve

	// Estado atual
	public static var lite:Bool = false;
	public static var maxNotes:Int = 500;

	static var key:String = null;
	static var peakMB:Float = 0;
	static var timer:Float = 0;

	static function profiles():Dynamic
	{
		if (FlxG.save.data.chartProfiles == null)
			FlxG.save.data.chartProfiles = {};
		return FlxG.save.data.chartProfiles;
	}

	/** Chame UMA vez ao iniciar o jogo (depois de FlxG.save.bind). */
	public static function checkLastCrash():Void
	{
		var last:String = FlxG.save.data.chartPlaying;
		if (last != null)
		{
			// a flag não foi apagada = o jogo crashou nessa chart
			Reflect.setField(profiles(), last, {heavy: true, peak: 0.0});
			FlxG.save.data.chartPlaying = null;
			FlxG.save.flush();
		}
	}

	/** Chame ao começar a música. Ex: begin(songName + '-' + difficulty) */
	public static function begin(songKey:String):Void
	{
		// AEX: liga/desliga pela opção Memory Options > ChartGuard
		enabled = ClientPrefs.data.chartGuard;
		if (!enabled)
		{
			// desligado: não deixa o modo leve "preso" de uma música anterior
			lite = false;
			maxNotes = userMaxNotes;
			key = null;
			return;
		}
		key = songKey;
		peakMB = 0;
		timer = 0;

		var p:Dynamic = Reflect.field(profiles(), key);
		lite = (p != null && p.heavy == true);
		maxNotes = lite ? liteMaxNotes : userMaxNotes;

		FlxG.save.data.chartPlaying = key; // flag de crash
		FlxG.save.flush();
	}

	/** Chame todo frame no update do PlayState. */
	public static function update(elapsed:Float):Void
	{
		if (!enabled || key == null) return;
		timer += elapsed;
		if (timer < 1) return; // mede 1x por segundo
		timer = 0;

		var mb:Float = System.totalMemory / 1048576;
		if (mb > peakMB) peakMB = mb;

		if (!lite && mb > ramLimitMB)
		{
			lite = true;
			maxNotes = liteMaxNotes;
			#if cpp
			cpp.vm.Gc.run(true);
			#end
		}
	}

	/** Pode spawnar mais uma nota? Use no loop de spawn. */
	public static inline function canSpawn(notesOnScreen:Int):Bool
		return !enabled || notesOnScreen < maxNotes;

	/** Chame ao sair da música (terminou ou saiu). */
	public static function end():Void
	{
		if (!enabled || key == null) return;

		var heavy:Bool = lite || peakMB > ramLimitMB * 0.9;
		Reflect.setField(profiles(), key, {heavy: heavy, peak: peakMB});

		FlxG.save.data.chartPlaying = null; // saiu normal: apaga a flag
		FlxG.save.flush();
		key = null;
	}

	/** Botão "resetar perfis" nas opções. */
	public static function resetProfiles():Void
	{
		FlxG.save.data.chartProfiles = {};
		FlxG.save.flush();
	}
}
