package backend;

import flixel.FlxG;
import openfl.system.System;

using StringTools;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

/**
 * MemoryGuard — AEX Engine
 * Monitora RAM, recupera recursos e protege contra charts gigantes.
 * Trabalha junto com ChartGuard.hx (use MemoryGuard.checkChart).
 *
 * Uso:
 *   PlayState.create()  -> MemoryGuard.init();
 *   PlayState.update()  -> MemoryGuard.update(elapsed);
 *   PlayState.destroy() -> MemoryGuard.stop();
 */
enum MemState
{
	NORMAL;
	WARNING;
	LOW;
	CRITICAL;
	RECOVERY;
}

enum ChartVerdict
{
	OK; // pode carregar normal
	INCREMENTAL; // carrega aos poucos / comprime
	DENY; // não carrega agora
}

typedef MemInfo =
{
	var totalMB:Float; // RAM total do aparelho
	var availMB:Float; // RAM disponível no aparelho
	var processMB:Float; // memória usada pelo processo da AEX
	var availPercent:Float; // availMB / totalMB * 100
}

class MemoryGuard
{
	public static var state(default, null):MemState = NORMAL;
	public static var info(default, null):MemInfo = {totalMB: 0, availMB: 0, processMB: 0, availPercent: 100};
	public static var enabled:Bool = true;

	// limites (% de RAM disponível do aparelho)
	public static var warnPercent:Float = 20;
	public static var lowPercent:Float = 12;
	public static var criticalPercent:Float = 6;

	static var timer:Float = 0;
	static var interval:Float = 1.0; // consulta a cada 1s, não todo frame
	static var recoveryCooldown:Float = 0;

	public static function init():Void
	{
		state = NORMAL;
		timer = 0;
		recoveryCooldown = 0;
		PerformanceMode.rememberOriginal();
		RAMMonitor.read();
		info = RAMMonitor.last;
	}

	public static function stop():Void
	{
		PerformanceMode.restore();
		state = NORMAL;
	}

	public static function update(elapsed:Float):Void
	{
		if (!enabled)
			return;

		if (recoveryCooldown > 0)
			recoveryCooldown -= elapsed;

		timer += elapsed;
		if (timer < interval)
			return;
		timer = 0;

		info = RAMMonitor.read();
		evaluate();
	}

	/** Chamado pelo sistema quando o Android avisa pressão de memória (onTrimMemory). */
	public static function onTrimMemory(level:Int):Void
	{
		// 15 = RUNNING_CRITICAL, 10 = RUNNING_LOW, 5 = RUNNING_MODERATE
		if (level >= 15)
			setState(CRITICAL);
		else if (level >= 10)
			setState(LOW);
		else if (level >= 5)
			setState(WARNING);
	}

	/** Pergunta se um chart pode ser carregado agora (usar no ChartGuard). */
	public static function checkChart(path:String):ChartVerdict
	{
		RAMMonitor.read();
		info = RAMMonitor.last;
		return ChartMemoryCheck.check(path, info);
	}

	/**
	 * Fluxo completo quando um chart pesado chega (use no ChartGuard):
	 *  1) mede a RAM e decide
	 *  2) se não cabe: libera o que é da própria AEX
	 *  3) se ainda não cabe: fecha os apps mais gulosos (via Shizuku)
	 *  4) devolve OK / INCREMENTAL (use ChartStream) / DENY
	 */
	public static function prepareChart(path:String):ChartVerdict
	{
		// chart pequeno: nem gasta tempo lendo a RAM
		if (ChartMemoryCheck.sizeMB(path) < ChartMemoryCheck.QUICK_SKIP_MB)
			return OK;

		var i = RAMMonitor.read();
		var verdict = ChartMemoryCheck.check(path, i);
		if (verdict == OK)
			return OK;

		var needMB = ChartMemoryCheck.needMB(path);
		trace('[MemoryGuard] Chart pesado recebido! Precisa de ~${Std.int(needMB)} MB');
		trace('[MemoryGuard] RAM do aparelho: só ${Std.int(i.availMB)} MB disponíveis');

		// 1) o que é nosso
		MemoryRecovery.run();
		i = RAMMonitor.read();
		verdict = ChartMemoryCheck.check(path, i);
		if (verdict == OK)
			return OK;

		// 2) apps de terceiros que mais gastam RAM
		if (AppKiller.isAvailable())
		{
			trace('[MemoryGuard] Procurando apps que mais gastam RAM...');
			var freed = AppKiller.freeUp(needMB + i.totalMB * 0.10);
			trace('[MemoryGuard] Liberou ~${Std.int(freed)} MB');
			i = RAMMonitor.read();
			verdict = ChartMemoryCheck.check(path, i);
		}
		else
			trace('[MemoryGuard] Sem Shizuku/rish: não dá pra fechar outros apps');

		info = i;
		trace('[MemoryGuard] Veredito final: $verdict | ${Std.int(i.availMB)} MB livres');
		return verdict;
	}

	/** True se o estado atual não deve aceitar carregamentos pesados. */
	public static function blocksHeavyLoads():Bool
	{
		return state == CRITICAL || state == RECOVERY;
	}

	static function evaluate():Void
	{
		var p = info.availPercent;
		var next:MemState = NORMAL;

		if (p <= criticalPercent)
			next = CRITICAL;
		else if (p <= lowPercent)
			next = LOW;
		else if (p <= warnPercent)
			next = WARNING;

		// histerese: só volta pra um estado melhor com 2% de folga
		if (stateRank(next) < stateRank(state) && state != RECOVERY && p < thresholdOf(state) + 2)
			return;

		setState(next);
	}

	static function setState(next:MemState):Void
	{
		if (next == state)
			return;

		var old = state;
		state = next;
		trace('[MemoryGuard] $old -> $next | disp: ${Std.int(info.availMB)} MB (${Std.int(info.availPercent)}%) | AEX: ${Std.int(info.processMB)} MB');

		switch (next)
		{
			case NORMAL:
				PerformanceMode.restore();
			case WARNING:
				CacheManager.prepare(); // só marca o que dá pra soltar
			case LOW:
				PerformanceMode.reduce();
			case CRITICAL:
				PerformanceMode.reduce();
				startRecovery();
			case RECOVERY:
		}
	}

	static function startRecovery():Void
	{
		if (recoveryCooldown > 0)
			return; // evita ficar limpando em loop

		state = RECOVERY;
		MemoryRecovery.run();
		recoveryCooldown = 5;

		// reavalia na hora com a memória já liberada
		info = RAMMonitor.read();
		state = CRITICAL;
		evaluate();
	}

	static inline function stateRank(s:MemState):Int
	{
		return switch (s)
		{
			case NORMAL: 0;
			case WARNING: 1;
			case LOW: 2;
			case CRITICAL | RECOVERY: 3;
		}
	}

	static inline function thresholdOf(s:MemState):Float
	{
		return switch (s)
		{
			case WARNING: MemoryGuard.warnPercent;
			case LOW: MemoryGuard.lowPercent;
			case CRITICAL | RECOVERY: MemoryGuard.criticalPercent;
			default: 100;
		}
	}
}

/** Lê RAM total/disponível do aparelho e memória do processo. */
class RAMMonitor
{
	public static var last:MemInfo = {totalMB: 0, availMB: 0, processMB: 0, availPercent: 100};

	public static function read():MemInfo
	{
		var total:Float = 0;
		var avail:Float = 0;
		var proc:Float = 0;

		#if (sys && (android || linux))
		try
		{
			// /proc/meminfo funciona no Android sem precisar de JNI
			for (line in File.getContent("/proc/meminfo").split("\n"))
			{
				if (line.startsWith("MemTotal:"))
					total = kb(line);
				else if (line.startsWith("MemAvailable:"))
					avail = kb(line);
			}
			// memória real (RSS) do processo da AEX
			for (line in File.getContent("/proc/self/status").split("\n"))
			{
				if (line.startsWith("VmRSS:"))
				{
					proc = kb(line);
					break;
				}
			}
		}
		catch (e:Dynamic) {}
		#end

		// fallback (Windows etc.): só a heap do Haxe
		if (proc <= 0)
			proc = System.totalMemoryNumber / 1048576;

		if (total <= 0)
		{
			// sem /proc: assume 4 GB e usa o processo como referência
			total = 4096;
			avail = Math.max(0, total - proc);
		}

		last = {
			totalMB: total,
			availMB: avail,
			processMB: proc,
			availPercent: avail / total * 100
		};
		return last;
	}

	// "MemTotal:   3891224 kB" -> MB
	static function kb(line:String):Float
	{
		var parts = line.split(" ").filter(s -> s.length > 0);
		return Std.parseFloat(parts[1]) / 1024;
	}
}

/** Recupera o que for da própria engine. Não mexe em outros apps. */
class MemoryRecovery
{
	public static function run():Void
	{
		var before = RAMMonitor.read().processMB;

		MusicManager.unloadOld();
		CacheManager.clearEngineCaches();
		TextureManager.freeUnused(); // já roda o GC respeitando o disableGC da engine

		var after = RAMMonitor.read().processMB;
		trace('[MemoryGuard] Recuperação: ${Std.int(before)} MB -> ${Std.int(after)} MB (liberou ${Std.int(before - after)} MB)');
	}
}

/** Texturas (gráficos) que não estão em uso. */
class TextureManager
{
	public static function freeUnused():Void
	{
		// H-Slice: solta os gráficos fora do localTrackedAssets e roda o GC (com a lógica do disableGC)
		Paths.clearUnusedMemory();
	}
}

/** Sons que ficaram em cache e não estão mais em uso. */
class MusicManager
{
	public static function unloadOld():Void
	{
		// mesma regra do Paths.clearStoredMemory, mas só pros sons (sem tocar nos gráficos)
		var dead:Array<String> = [];
		for (key in Paths.currentTrackedSounds.keys())
			if (!Paths.localTrackedAssets.contains(key) && !Paths.dumpExclusions.contains(key))
				dead.push(key);

		for (key in dead)
		{
			openfl.Assets.cache.clear(key);
			Paths.currentTrackedSounds.remove(key);
		}
	}
}

/** Caches da AEX. Registre os seus com CacheManager.register(). */
class CacheManager
{
	static var cleaners:Array<Void->Void> = [];

	public static function register(cleaner:Void->Void):Void
	{
		cleaners.push(cleaner);
	}

	public static function prepare():Void
	{
		// espaço pra marcar recursos candidatos a liberar no WARNING
	}

	public static function clearEngineCaches():Void
	{
		for (c in cleaners)
		{
			try
			{
				c();
			}
			catch (e:Dynamic) {}
		}
	}
}

/** Reduz efeitos gráficos quando a memória aperta e restaura depois. */
class PerformanceMode
{
	static var reduced:Bool = false;
	static var oLowQuality:Bool = false;
	static var oShaders:Bool = true;
	static var oAntialiasing:Bool = true;

	public static function rememberOriginal():Void
	{
		reduced = false;
		oLowQuality = ClientPrefs.data.lowQuality;
		oShaders = ClientPrefs.data.shaders;
		oAntialiasing = ClientPrefs.data.antialiasing;
	}

	public static function reduce():Void
	{
		if (reduced)
			return;
		reduced = true;
		ClientPrefs.data.lowQuality = true;
		ClientPrefs.data.shaders = false;
		ClientPrefs.data.antialiasing = false;
		trace('[MemoryGuard] Modo de desempenho: efeitos reduzidos');
	}

	public static function restore():Void
	{
		if (!reduced)
			return;
		reduced = false;
		ClientPrefs.data.lowQuality = oLowQuality;
		ClientPrefs.data.shaders = oShaders;
		ClientPrefs.data.antialiasing = oAntialiasing;
		trace('[MemoryGuard] Modo de desempenho: efeitos restaurados');
	}
}

/** Decide se um chart (JSON) cabe na memória antes de carregar. */
class ChartMemoryCheck
{
	// um JSON parseado ocupa várias vezes o tamanho do arquivo na RAM
	static inline var PARSE_MULTIPLIER:Float = 6;
	// pedaço máximo lido de uma vez na leitura incremental
	public static inline var CHUNK_BYTES:Int = 8 * 1024 * 1024;

	/** Charts menores que isso passam direto, sem checar a RAM. */
	public static inline var QUICK_SKIP_MB:Float = 20;

	public static function sizeMB(path:String):Float
	{
		#if sys
		try
		{
			if (FileSystem.exists(path))
				return FileSystem.stat(path).size / 1048576;
		}
		catch (e:Dynamic) {}
		#end
		return 0;
	}

	/** RAM estimada pra carregar o chart de uma vez (JSON parseado). */
	public static function needMB(path:String):Float
	{
		#if sys
		if (FileSystem.exists(path))
			return FileSystem.stat(path).size / 1048576 * PARSE_MULTIPLIER;
		#end
		return 0;
	}

	public static function check(path:String, info:MemInfo):ChartVerdict
	{
		#if sys
		if (!FileSystem.exists(path))
			return OK;

		var sizeMB = FileSystem.stat(path).size / 1048576;
		var needMB = sizeMB * PARSE_MULTIPLIER;

		// sempre deixa uma margem pro sistema (10% da RAM total)
		var safeAvail = info.availMB - info.totalMB * 0.10;

		// cabe folgado de uma vez
		if (needMB <= safeAvail && sizeMB <= 100)
			return OK;

		// não cabe de uma vez: com ChartStream só precisa de ~2x o arquivo
		// (as notas ficam na RAM, mas sem o custo do Json.parse inteiro)
		if (sizeMB * 2 <= safeAvail && !MemoryGuard.blocksHeavyLoads())
			return INCREMENTAL;

		return DENY;
		#end
		return OK;
	}
}
