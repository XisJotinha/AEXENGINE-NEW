package aex.rendering;

import haxe.io.Bytes;
import haxe.io.Output;

/**
 * Escrita direta para a Rendering Mode: capturou, escreveu, próximo.
 * Sem fila, nada se acumula e nenhum frame é descartado. Se a saída
 * for lenta, o render espera.
 */
class RenderingGuard {
    public var frames(default, null):Int = 0;

    /** Passo fixo do jogo, em segundos. Use no lugar do tempo real. */
    public var step(default, null):Float;

    var output:Output;
    var frameBytes:Int;
    var failed:Bool = false;

    public function new(output:Output, width:Int, height:Int, fps:Int = 60) {
        if (output == null || width <= 0 || height <= 0 || fps <= 0)
            throw "RenderingGuard: configuração inválida";

        var size:Float = 4.0 * width * height;
        if (size > 64 * 1024 * 1024)
            throw "RenderingGuard: resolução grande demais";

        this.output = output;
        this.frameBytes = Std.int(size);
        this.step = 1 / fps;
    }

    /** Chame uma vez por frame, depois de desenhar. Pixels de 32 bits. */
    public function write(pixels:Bytes):Void {
        if (failed) throw "RenderingGuard: render já falhou";

        // o buffer pode ser maior que o frame, nunca menor
        if (pixels == null || pixels.length < frameBytes) {
            failed = true;
            throw "RenderingGuard: frame " + frames + " incompleto";
        }

        try {
            output.writeFullBytes(pixels, 0, frameBytes);
        } catch (e:Dynamic) {
            failed = true;
            throw "RenderingGuard: erro no frame " + frames + ": " + e;
        }
        frames++;
    }

    /** Tempo exato da música neste frame, em ms (sem acumular erro). */
    public function songTime():Float {
        return frames * 1000.0 * step;
    }

    public function close():Void {
        output.flush();
        output.close();
    }
}
