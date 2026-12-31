package backend;

#if android
import lime.system.JNI;
import lime.graphics.PixelFormat;
import states.PlayState;

/** Versão Android do FFMpeg.hx: mesma interface, grava com MediaCodec.
    Etapa 2: música inteira, com Inst + Voices. */
class AndroidVideo
{
	/** FPS escolhido no menu. */
	public static var FPS(get, never):Int;

	static function get_FPS():Int
	{
		var value:Null<Int> = Std.parseInt(ClientPrefs.data.renderFps);
		return value != null && value > 0 ? value : 60;
	}

	static inline var CLASSE:String = 'org/aex/render/AEXRender';

	public var wentPreview:String = null;

	var jStart:Dynamic;
	var jFrame:Dynamic;
	var jFinish:Dynamic;
	var jProgress:Dynamic;
	var jDone:Dynamic;
	var jPrepare:Dynamic;
	var audio:String = '';
	var width:Int;
	var height:Int;
	var frames:Int = 0;
	var lastPosition:Float = Math.NEGATIVE_INFINITY;
	var startPosition:Float = 0;
	var active:Bool = false;

	public function new() {}

	public function init():Void
	{
		destroy();
		wentPreview = null;
		frames = 0;
		lastPosition = Math.NEGATIVE_INFINITY;
		jPrepare = JNI.createStaticMethod(CLASSE, 'prepare', '(Ljava/lang/String;I)V');
		jStart = JNI.createStaticMethod(CLASSE, 'start', '(IIILjava/lang/String;)Ljava/lang/String;');
		jFrame = JNI.createStaticMethod(CLASSE, 'frame', '([BII)Ljava/lang/String;');
		jFinish = JNI.createStaticMethod(CLASSE, 'finish', '(Ljava/lang/String;I)Ljava/lang/String;');
		jProgress = JNI.createStaticMethod(CLASSE, 'progress', '(Ljava/lang/String;F)V');
		jDone = JNI.createStaticMethod(CLASSE, 'done', '(Ljava/lang/String;)V');
	}

	public function setup():Void
	{
		var window = lime.app.Application.current.window;
		var image = window.readPixels();
		// altura escolhida no menu, sem passar da tela; largura proporcional
		var quality:Null<Int> = Std.parseInt(ClientPrefs.data.renderQuality);
		var target:Int = quality != null && quality > 0 ? quality : 720;
		height = Std.int(Math.min(target, image.height) / 2) * 2;
		width = Std.int(image.width * height / image.height / 2) * 2;

		var song:String = Paths.formatToSongPath(PlayState.SONG.song);
		var error:String = jStart(width, height, FPS, song + '_AEX_' + Std.int(Date.now().getTime() / 1000) + '.mp4');
		if (error != '') wentPreview = error;
		else
		{
			// tamanho do borrão em centésimos de % da altura do vídeo
			var blur:Int = switch (ClientPrefs.data.motionBlur)
			{
				case 'Leve': 35; // 0,35%
				case 'Médio': 75; // 0,75%
				case 'Alto': 160; // 1,60%
				default: 0;
			}
			JNI.createStaticMethod(CLASSE, 'blur', '(I)V')(blur);
			active = true;
			audio = audioFiles();
			var kbps:Null<Int> = Std.parseInt(ClientPrefs.data.renderAudio);
			jPrepare(audio, (kbps != null ? kbps : 128) * 1000); // adianta o áudio
			jProgress('00:00.00', 0.0);
		}
	}

	public function pipeFrame():Void
	{
		// no máximo 1 passo de jogo por quadro desenhado, pro vídeo não pular
		@:privateAccess FlxG.game._maxAccumulation = FlxG.game._stepMS;

		if (!active || Conductor.songPosition == lastPosition) return;
		lastPosition = Conductor.songPosition;
		if (frames == 0) startPosition = lastPosition;

		var image = lime.app.Application.current.window.readPixels();
		image.format = PixelFormat.RGBA32;
		var error:String = jFrame(image.buffer.data.buffer.getData(), image.width, image.height);
		if (error != '')
		{
			active = false;
			throw error;
		}

		// solta as capturas antigas da RAM (2x por segundo a 60 FPS)
		#if cpp
		if ((frames + 1) % Std.int(FPS / 2) == 0)
			cpp.vm.Gc.run(true);
		#end

		if (++frames % 30 == 0) // menos chamadas JNI
		{
			var ms:Float = Math.max(0, Conductor.songPosition);
			var total:Float = FlxG.sound.music != null ? FlxG.sound.music.length : 0;
			var cs:Int = Std.int(ms / 10);
			var time:String = pad(Std.int(cs / 6000)) + ':' + pad(Std.int(cs / 100) % 60) + '.' + pad(cs % 100);
			jProgress(time, total > 0 ? Math.min(1, ms / total) : 0.0);
		}
	}

	public function destroy():Void
	{
		if (!active) return;
		active = false;
		jDone("Juntando o áudio...");
		var result:String = jFinish(audio, Std.int(-startPosition));
		ClientPrefs.data.ffmpegMode = false;
		ClientPrefs.saveSettings();
		jDone(result);
	}

	/** Copia Inst/Voices (do mod ou do APK) pra arquivos temporários. */
	static function audioFiles():String
	{
		var song:String = Paths.formatToSongPath(PlayState.SONG.song);
		var found:Array<String> = [];
		for (file in ['Inst', 'Voices', 'Voices-Player', 'Voices-Opponent'])
		{
			var bytes:haxe.io.Bytes = null;
			var modPath:String = #if MODS_ALLOWED Paths.modFolders('songs/$song/$file.ogg') #else '' #end;
			if (modPath != '' && sys.FileSystem.exists(modPath))
				bytes = sys.io.File.getBytes(modPath);
			else
				for (id in ['songs:assets/songs/$song/$file.ogg', 'assets/songs/$song/$file.ogg'])
					if (bytes == null && openfl.utils.Assets.exists(id))
						bytes = openfl.utils.Assets.getBytes(id);
			if (bytes == null) continue;
			var path:String = lime.system.System.applicationStorageDirectory + 'aex_$file.ogg';
			sys.io.File.saveBytes(path, bytes);
			found.push(path);
		}
		return found.join('\n');
	}

	static function pad(n:Int):String
		return StringTools.lpad(Std.string(n), '0', 2);
}
#end
