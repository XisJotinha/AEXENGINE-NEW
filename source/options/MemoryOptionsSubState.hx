package options;

class MemoryOptionsSubState extends BaseOptionsMenu
{
	public function new()
	{
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Memory Options Menu", null);
		#end

		title = 'Memory Options';
		rpcTitle = 'Memory Options Menu'; // for Discord Rich Presence

		var option:Option = new Option('ChartGuard',
			"Ideal se você quer menos lag com o botplay, mas não é ideal se você joga manualmente.",
			'chartGuard',
			BOOL);
		addOption(option);

		var option:Option = new Option('MemoryGuard',
			"ela faz um trabalho melhor em música de spam, se tu não entende bem; ativa isso.",
			'memoryGuard',
			BOOL);
		addOption(option);

		#if android
		var option:Option = new Option('Rendering Mode',
			"Ative e escolha uma música para gravar em Download/AEX Render.",
			'ffmpegMode',
			BOOL);
		option.onChange = function() {
			if (ClientPrefs.data.ffmpegMode) openSubState(new options.RenderPickerSubState());
		};
		addOption(option);

		var option:Option = new Option('Qualidade do vídeo',
			"Maior fica mais bonito, mas demora mais. Nunca passa da resolução da tela.",
			'renderQuality',
			STRING,
			['144p', '240p', '360p', '520p', '720p', '1080p', '2160p']);
		addOption(option);

		var option:Option = new Option('FPS do vídeo',
			"Menos FPS renderiza mais rápido, mas fica menos fluido.",
			'renderFps',
			STRING,
			['15', '30', '45', '60']);
		addOption(option);

		var option:Option = new Option('Bitrate do áudio (kbps)',
			"128 é o normal. 8 ou 16 deixam o áudio bosta, ideal pra shitpost.",
			'renderAudio',
			STRING,
			['8', '16', '32', '64', '128', '192']);
		addOption(option);

		var option:Option = new Option('Motion Blur',
			"Rastro de movimento no vídeo renderizado. Alto deixa mais borrado.",
			'motionBlur',
			STRING,
			['Desligado', 'Leve', 'Médio', 'Alto']);
		addOption(option);
		#end

		super();
	}

	#if android
	override function closeSubState()
	{
		super.closeSubState();
		reloadCheckboxes();
	}
	#end
}
