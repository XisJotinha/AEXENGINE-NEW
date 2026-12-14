package debug;

import openfl.display.Sprite;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;

class FPSBg extends Sprite
{
	var bgCard:Sprite;
	var archText:TextField;
	var urlText:TextField;
	var isShow:Bool = false;
	public var offsetY:Float = 0;
	public var offsetX:Float = 0;

	// tamanho da caixa cinza
	static inline var CARD_W:Float = 340;
	static inline var CARD_H:Float = 96;

	public function new()
	{
		super();

		// caixa cinza
		bgCard = new Sprite();
		bgCard.graphics.beginFill(0x000000, 0.5);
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

	public inline function relocate(X:Float, Y:Float, isWide:Bool = false)
	{
		// pequena folga em volta do texto do contador
		offsetX = -8;
		offsetY = -4;

		if (isWide) {
			x = X + offsetX; y = Y + offsetY;
		} else {
			x = FlxG.game.x + X + offsetX;
			y = FlxG.game.y + Y + offsetY;
		}
	}
}
