package aex.rendering;

import haxe.io.Bytes;
import haxe.io.Output;

/**
 * Escrita direta para a Rendering Mode: capturou, escreveu, próximo.
 * Sem fila, nada se acumula e nenhum frame é descartado. Se a saída
 * for lenta, o render espera.
 */
@:nullSafety(Off)
final class RenderingGuard {
    public var frames(default, null):Int = 0;

    /** Passo fixo do jogo, em segundos. Use no lugar do tempo real. */
    public final step:Float;

    final output:Output;
    final frameBytes:Int;
    final fps:Int;
    var failed:Bool = false;
    var closed:Bool = false;

    public function new(output:Output, width:Int, height:Int, fps:Int = 60) {
        if (output == null || width <= 0 || height <= 0 || fps <= 0)
            throw "RenderingGuard: configuração inválida";

        final size:Float = 4.0 * width * height;
        if (size > 64 * 1024 * 1024)
            throw "RenderingGuard: resolução grande demais";

        this.output = output;
        this.frameBytes = Std.int(size);
        this.fps = fps;
        this.step = 1 / fps;
    }

    /** Chame uma vez por frame, depois de desenhar. Pixels de 32 bits. */
    public function write(pixels:Bytes):Void {
        if (failed || closed) throw "RenderingGuard: render já falhou ou foi fechado";

        // o buffer pode ser maior que o frame, nunca menor
        if (pixels == null || pixels.length < frameBytes) fail("incompleto");

        try {
            output.writeFullBytes(pixels, 0, frameBytes);
        } catch (e:Dynamic) {
            fail("com erro: " + e);
        }
        frames++;
    }

    /** Tempo exato da música neste frame, em ms (sem acumular erro). */
    public inline function songTime():Float {
        return frames * 1000.0 / fps;
    }

    public function close():Void {
        if (closed) return;
        closed = true;
        try {
            output.flush();
        } catch (e:Dynamic) {
            output.close(); // fecha mesmo se o flush falhar
            throw e;
        }
        output.close();
    }

    function fail(reason:String):Void {
        failed = true;
        throw "RenderingGuard: frame " + frames + " " + reason;
    }
}
