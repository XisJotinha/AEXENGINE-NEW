package debug;

import openfl.Lib;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;
import states.PlayState;

class FPSBg extends Sprite
{
	var bgCard:Sprite;
	var archText:TextField;
	var urlText:TextField;
	var renderText:TextField;
	var gcText:TextField;
	var recordText:TextField;
	var thearchyText:TextField;
	var isShow:Bool = false;
	public var offsetY:Float = 0;
	public var offsetX:Float = 0;

	// avisos que aparecem ou somem conforme as opções
	var showRender:Bool = false;
	var showNoGC:Bool = false;
	var showRecord:Bool = false;

	// tremor do "Sem GC"
	var lastShakeStep:Int = -1;
	var shakeX:Float = 0;
	var shakeY:Float = 0;

	// tamanho da caixa
	static inline var CARD_W:Float = 340;
	static inline var CARD_H:Float = 96;

	// avisos, alinhados à direita (cada um numa linha)
	static inline var LABEL_W:Float = 140;
	static inline var LABEL_STEP:Float = 18;

	public function new()
	{
		super();

		// caixa cinza com 60% de opacidade
		bgCard = new Sprite();
		bgCard.graphics.beginFill(0x9E9E9E, 0.6);
		bgCard.graphics.drawRect(0, 0, CARD_W, CARD_H);
		bgCard.graphics.endFill();
		addChild(bgCard);

		// arquitetura do processador (grande, embaixo à esquerda)
		archText = makeText(26, TextFormatAlign.LEFT);
		archText.width = 170;
		archText.x = 6;
		archText.y = CARD_H - 38;
		addChild(archText);

		// link (pequeno, embaixo à direita)
		urlText = makeText(12, TextFormatAlign.RIGHT);
		urlText.width = 150;
		urlText.x = CARD_W - 150 - 6;
		urlText.y = CARD_H - 22;
		urlText.text = "github.com/XisJotinha";
		addChild(urlText);

		// aviso do modo render (muda de texto a cada 0,3 s)
		renderText = makeText(14, TextFormatAlign.RIGHT);
		renderText.width = LABEL_W;
		renderText.text = "Renderizando";
		renderText.visible = false;
		addChild(renderText);

		// aviso "Sem GC" (treme de leve)
		gcText = makeText(14, TextFormatAlign.RIGHT);
		gcText.width = LABEL_W;
		gcText.text = "Sem GC";
		gcText.visible = false;
		addChild(gcText);

		// aviso "Modo Recorde" (pula fraco)
		recordText = makeText(14, TextFormatAlign.RIGHT);
		recordText.width = LABEL_W;
		recordText.text = "Modo Recorde";
		recordText.visible = false;
		addChild(recordText);

		// aviso de música Thearchy (topo, à direita)
		thearchyText = makeText(14, TextFormatAlign.RIGHT);
		thearchyText.width = 190;
		thearchyText.x = CARD_W - 190 - 6;
		thearchyText.y = 4;
		thearchyText.text = "THEARCHY OVERKILL!!!1!1!1";
		thearchyText.visible = false;
		addChild(thearchyText);

		addEventListener(Event.ENTER_FRAME, onFrame);
	}

	function makeText(size:Int, align:TextFormatAlign):TextField
	{
		var t:TextField = new TextField();
		t.selectable = false;
		t.mouseEnabled = false;
		t.multiline = false;
		t.wordWrap = false;

		var fmt:TextFormat = new TextFormat(Paths.font("Rajdhani-Bold.ttf"), size, 0xFFFFFF);
		fmt.align = align;
		t.defaultTextFormat = fmt;
		t.height = size + 10;
		return t;
	}

	// chamado pelo contador de FPS pra mostrar a arquitetura
	public function setArch(name:String):Void
	{
		if (archText.text != name) archText.text = name;
	}

	// chamado pelo contador de FPS pra ligar ou desligar os avisos
	public function setStatus(render:Bool, noGC:Bool, record:Bool):Void
	{
		showRender = render;
		showNoGC = noGC;
		showRecord = record;
	}

	// anima os avisos a cada quadro
	function onFrame(e:Event):Void
	{
		var t:Float = Lib.getTimer();
		var labelX:Float = CARD_W - LABEL_W - 6;
		var row:Int = 0;

		// só aparece jogando uma música com "thearchy" no nome
		var song = PlayState.SONG;
		var isThearchy:Bool = Std.isOfType(FlxG.state, PlayState)
			&& song != null
			&& song.song.toLowerCase().indexOf("thearchy") != -1;
		thearchyText.visible = isThearchy;
		if (isThearchy) row++; // os outros avisos descem uma linha

		// "Renderizando" <-> "Renderizando notas..." a cada 0,3 segundo
		renderText.visible = showRender;
		if (showRender)
		{
			var txt:String = (Std.int(t / 300) % 2 == 0) ? "Renderizando" : "Renderizando notas...";
			if (renderText.text != txt) renderText.text = txt;
			renderText.x = labelX;
			renderText.y = 4 + row * LABEL_STEP;
			row++;
		}

		// "Sem GC" treme de leve (muda de posição a cada 50 ms)
		gcText.visible = showNoGC;
		if (showNoGC)
		{
			var step:Int = Std.int(t / 50);
			if (step != lastShakeStep)
			{
				lastShakeStep = step;
				shakeX = Math.random() * 3 - 1.5;
				shakeY = Math.random() * 2 - 1;
			}
			gcText.x = labelX + shakeX;
			gcText.y = 4 + row * LABEL_STEP + shakeY;
			row++;
		}

		// "Modo Recorde" pula fraco
		recordText.visible = showRecord;
		if (showRecord)
		{
			recordText.x = labelX;
			recordText.y = 4 + row * LABEL_STEP - Math.abs(Math.sin(t / 170)) * 3;
			row++;
		}
	}

	public inline function relocate(X:Float, Y:Float, isWide:Bool = false)
	{
		// caixa encostada no canto do jogo, sem cortar
		offsetX = 0;
		offsetY = 0;

		if (isWide) {
			x = X + offsetX; y = Y + offsetY;
		} else {
			x = FlxG.game.x + X + offsetX;
			y = FlxG.game.y + Y + offsetY;
		}
	}
}
