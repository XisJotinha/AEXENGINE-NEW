package backend;

import backend.MemoryGuard.RAMMonitor;
#if sys
import sys.io.Process;
#end

typedef AppMem =
{
	var pkg:String;
	var mb:Float;
}

/**
 * AppKiller — AEX Engine
 * Vê quais apps estão gastando mais RAM e força a parada deles.
 *
 * O Android NÃO deixa um app comum fazer isso sozinho. Aqui funciona
 * via Shizuku + rish (shell com permissão de ADB). Sem Shizuku, o
 * AppKiller se desativa sozinho e o MemoryGuard segue sem ele.
 *
 * Segurança:
 *  - só mexe em apps INSTALADOS (pm list packages -3), nunca em apps de sistema
 *  - nunca fecha a própria AEX, o Shizuku e quem estiver em `protectedPkgs`
 *  - para assim que a RAM necessária estiver livre
 *  - limite de kills por chamada
 */
class AppKiller
{
	public static var enabled:Bool = true;

	/** Onde a AEX guarda o rish (pasta privada; é copiado sozinho, você não mexe aqui). */
	public static var rishPath:String = "/data/data/com.mrblueaex/files/rish";

	/** Pasta onde VOCÊ coloca os 2 arquivos exportados pelo Shizuku (rish e rish_shizuku.dex). */
	public static var sourceDir:String = "/storage/emulated/0/Download/AEX-RISHTEST";

	public static var ownPackage:String = "com.mrblueaex";
	public static var maxKills:Int = 8;

	/** Apps que NUNCA são fechados (ajuste: Termux, teclado, launcher, etc.). */
	public static var protectedPkgs:Array<String> = [
		"moe.shizuku.privileged.api",
		"com.termux",
		"com.mrblueaex",
		"bin.mt.plus",
		"com.sec.android.app.launcher",
		"com.google.android.inputmethod.latin",
		"com.samsung.android.honeyboard"
	];

	static var checked:Bool = false;
	static var works:Bool = false;

	public static function isAvailable():Bool
	{
		#if (sys && android)
		if (!enabled)
			return false;
		if (!checked)
		{
			checked = true;
			installRish();
			var out = shell("id");
			works = out.indexOf("uid=2000") != -1 || out.indexOf("uid=0") != -1;
			trace('[AppKiller] ' + (works ? 'Shizuku/rish OK' : 'sem acesso (Shizuku não autorizado?)'));
		}
		return works;
		#else
		return false;
		#end
	}

	/**
	 * Fecha apps guloso até `needAvailMB` ficar livre.
	 * @return quantos MB foram liberados (aprox.)
	 */
	public static function freeUp(needAvailMB:Float):Float
	{
		#if (sys && android)
		if (!isAvailable())
			return 0;

		var startAvail = RAMMonitor.read().availMB;
		var thirdParty = installedApps();
		var list = topConsumers();
		var kills = 0;

		for (app in list)
		{
			if (RAMMonitor.read().availMB >= needAvailMB || kills >= maxKills)
				break;
			if (thirdParty.indexOf(app.pkg) == -1 || isProtected(app.pkg))
				continue;

			trace('[AppKiller] Parando ${app.pkg} (${Std.int(app.mb)} MB)');
			shell("am force-stop " + app.pkg);
			kills++;
			Sys.sleep(0.3); // deixa o kernel devolver a RAM
		}

		return RAMMonitor.read().availMB - startAvail;
		#else
		return 0;
		#end
	}

	/**
	 * Copia rish + rish_shizuku.dex de Download/AEX-RISHTEST pra pasta privada da AEX.
	 * Só copia se ainda não estiver lá. O .dex fica somente-leitura (o Android 14+ exige).
	 */
	static function installRish():Void
	{
		#if sys
		try
		{
			var dir = haxe.io.Path.directory(rishPath);
			var dex = dir + "/rish_shizuku.dex";

			if (sys.FileSystem.exists(rishPath) && sys.FileSystem.exists(dex))
				return; // já instalado

			var srcRish = sourceDir + "/rish";
			var srcDex = sourceDir + "/rish_shizuku.dex";
			if (!sys.FileSystem.exists(srcRish) || !sys.FileSystem.exists(srcDex))
			{
				trace('[AppKiller] Faltam arquivos em $sourceDir (precisa de rish e rish_shizuku.dex)');
				return;
			}

			if (!sys.FileSystem.exists(dir))
				sys.FileSystem.createDirectory(dir);

			// se um dex antigo existir, ele está somente-leitura: apaga antes de copiar
			if (sys.FileSystem.exists(dex))
			{
				Sys.command("chmod", ["600", dex]);
				sys.FileSystem.deleteFile(dex);
			}

			sys.io.File.copy(srcRish, rishPath);
			sys.io.File.copy(srcDex, dex);
			Sys.command("chmod", ["400", dex]);
			trace('[AppKiller] rish copiado de $sourceDir');
		}
		catch (e:Dynamic)
		{
			trace('[AppKiller] Erro ao copiar o rish: $e');
		}
		#end
	}

	static function isProtected(pkg:String):Bool
	{
		return pkg == ownPackage || protectedPkgs.indexOf(pkg) != -1;
	}

	/** Apps de terceiros instalados. */
	static function installedApps():Array<String>
	{
		var res:Array<String> = [];
		for (line in shell("pm list packages -3").split("\n"))
		{
			line = StringTools.trim(line);
			if (StringTools.startsWith(line, "package:"))
				res.push(line.substr(8));
		}
		return res;
	}

	/** Lê o `dumpsys meminfo` e devolve os processos do mais pesado pro mais leve. */
	static function topConsumers():Array<AppMem>
	{
		var res:Array<AppMem> = [];
		var out = shell("dumpsys meminfo");
		var re = ~/^\s*([\d,\.]+)K: ([^\s]+) \(pid/;
		var inSection = false;

		for (line in out.split("\n"))
		{
			if (line.indexOf("Total PSS by process:") != -1)
			{
				inSection = true;
				continue;
			}
			if (inSection && StringTools.trim(line) == "")
				break;
			if (inSection && re.match(line))
			{
				var kb = Std.parseFloat(StringTools.replace(StringTools.replace(re.matched(1), ",", ""), ".", ""));
				// o processo pode ser "com.app:servico" -> pacote é antes do ":"
				var pkg = re.matched(2).split(":")[0];
				res.push({pkg: pkg, mb: kb / 1024});
			}
		}

		res.sort((a, b) -> a.mb < b.mb ? 1 : (a.mb > b.mb ? -1 : 0));
		return res;
	}

	static function shell(cmd:String):String
	{
		#if sys
		try
		{
			Sys.putEnv("RISH_APPLICATION_ID", ownPackage);
			var p = new Process("sh", [rishPath, "-c", cmd]);
			var out = p.stdout.readAll().toString();
			p.close();
			return out;
		}
		catch (e:Dynamic) {}
		#end
		return "";
	}
}
