package mikolka.vslice.ui.disclaimer;

import flixel.FlxSprite;
import flixel.FlxState;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;

class OutdatedState extends WarningState
{
	public function new(newVersion:String, nextState:FlxState)
	{
		final bro:String = #if mobile 'kiddo' #else 'bro' #end;
		final escape:String = (controls.mobileC) ? 'B' : 'ESCAPE';

		var guh:StringBuf = new StringBuf();

		guh.add('Sup $bro, looks like you\'re running an\n');
		guh.add('outdated version of H-Slice Engine (${MainMenuState.hrkVersion}),\n');
		guh.add('please update to $newVersion!\n');
		guh.add('Press $escape to proceed anyway.\n\n');
		guh.add('Thank you for using the Engine!\n');

		super(guh.toString(), () ->
		{
			CoolUtil.browserLoad("https://github.com/HRK-EXEX/H-Slice/releases");
		}, null, nextState);
	}
}

class FlashingState extends WarningState
{
	var epa:FlxSprite;
	var aviso:FlxSprite;

	public function new(nextState:FlxState)
	{
		// o texto é vazio porque agora o aviso é feito com as imagens
		super("", () ->
		{
			#if LEGACY_PSYCH
			ClientPrefs.flashing = false;
			#else
			ClientPrefs.data.flashing = false;
			#end
			ClientPrefs.saveSettings();
		}, null, nextState);
	}

	override function create()
	{
		super.create(); // fundo preto, botões A/B e a lógica de sair
		warnText.visible = false;

		epa = new FlxSprite(0, 0, Paths.image('epa'));
		aviso = new FlxSprite(0, 0, Paths.image('aviso'));

		for (s in [epa, aviso])
		{
			s.setGraphicSize(FlxG.width, FlxG.height);
			s.updateHitbox();
			s.screenCenter();
			s.antialiasing = ClientPrefs.data.antialiasing;
			add(s);
		}

		// "EPA!" começa no meio da tela e sobe; o texto aparece com fade
		var yFinal:Float = epa.y;
		epa.y = yFinal + 150 * (FlxG.height / 720);
		aviso.alpha = 0;

		FlxTween.tween(epa, {y: yFinal}, 0.4, {startDelay: 0.5, ease: FlxEase.cubeOut});
		FlxTween.tween(aviso, {alpha: 1}, 0.4, {startDelay: 0.5, ease: FlxEase.cubeOut});
	}

	override function update(elapsed:Float)
	{
		var jaSaiu:Bool = leftState;
		super.update(elapsed);

		// ao apertar A ou B, as imagens somem com fade
		if (!jaSaiu && leftState)
		{
			FlxTween.cancelTweensOf(epa);
			FlxTween.cancelTweensOf(aviso);
			FlxTween.tween(epa, {alpha: 0}, 0.5);
			FlxTween.tween(aviso, {alpha: 0}, 0.5);
		}
	}
}
