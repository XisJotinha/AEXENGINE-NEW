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
		var option:Option = new Option('Rendering Mode (teste)',
			"Ative e escolha uma música para gravar em Download/AEX Render.",
			'ffmpegMode',
			BOOL);
		option.onChange = function() {
			if (ClientPrefs.data.ffmpegMode) openSubState(new options.RenderPickerSubState());
		};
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
