package backend;

#if android
import lime.system.JNI;
import lime.graphics.PixelFormat;
import states.PlayState;

/** Versão Android do FFMpeg.hx: mesma interface, grava com MediaCodec.
    Etapa 1: teste de 10 segundos, 30 FPS, sem áudio. */
class AndroidVideo
{
	public static inline var FPS:Int = 30;
	static inline var MAX_FRAMES:Int = 300;
	static inline var CLASSE:String = 'org/aex/render/AEXRender';

	public var wentPreview:String = null;

	var jStart:Dynamic;
	var jFrame:Dynamic;
	var jFinish:Dynamic;
	var width:Int;
	var height:Int;
	var frames:Int = 0;
	var lastPosition:Float = Math.NEGATIVE_INFINITY;
	var active:Bool = false;

	public function new() {}

	public function init():Void
	{
		destroy();
		wentPreview = null;
		frames = 0;
		lastPosition = Math.NEGATIVE_INFINITY;
		jStart = JNI.createStaticMethod(CLASSE, 'start', '(IIILjava/lang/String;)Ljava/lang/String;');
		jFrame = JNI.createStaticMethod(CLASSE, 'frame', '([BII)Ljava/lang/String;');
		jFinish = JNI.createStaticMethod(CLASSE, 'finish', '()Ljava/lang/String;');
	}

	public function setup():Void
	{
		var window = lime.app.Application.current.window;
		var image = window.readPixels();
		width = Std.int(image.width / 2) * 2;
		height = Std.int(image.height / 2) * 2;

		var song:String = Paths.formatToSongPath(PlayState.SONG.song);
		var error:String = jStart(width, height, FPS, song + '_AEX_' + Std.int(Date.now().getTime() / 1000) + '.mp4');
		if (error != '') wentPreview = error;
		else active = true;
	}

	public function pipeFrame():Void
	{
		// no máximo 1 passo de jogo por quadro desenhado, pro vídeo não pular
		@:privateAccess FlxG.game._maxAccumulation = FlxG.game._stepMS;

		if (!active || Conductor.songPosition == lastPosition) return;
		lastPosition = Conductor.songPosition;

		var image = lime.app.Application.current.window.readPixels();
		image.format = PixelFormat.RGBA32;
		var error:String = jFrame(image.buffer.data.buffer.getData(), image.width, image.height);
		if (error != '')
		{
			active = false;
			throw error;
		}
		if (++frames >= MAX_FRAMES) destroy();
	}

	public function destroy():Void
	{
		if (!active) return;
		active = false;
		var result:String = jFinish();
		lime.app.Application.current.window.alert(result, 'AEX Render');
	}
}
#end
