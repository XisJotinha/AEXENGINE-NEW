package aex.rendering;

enum abstract GuardState(String) {
    var NORMAL = "NORMAL";
    var WARNING = "WARNING";
    var PROTECTED = "PROTECTED";
    var RECOVERING = "RECOVERING";
    var ERROR = "ERROR";
}

/**
 * RenderingGuard
 *
 * A small, platform-independent controller for an offline rendering pipeline.
 *
 * IMPORTANT:
 * - The host renderer must call frameQueued() before accepting a frame.
 * - The host renderer must call frameProcessed() only after the frame has
 *   actually finished its work.
 * - The host application must supply memory measurements via updateMemory().
 * - This class does not itself pause threads, encode MP4, or recover from
 *   fatal native/JVM out-of-memory conditions.
 */
class RenderingGuard {
    public static var instance(default, null):RenderingGuard;

    public var state(default, null):GuardState = NORMAL;

    /** Maximum number of frames allowed in the host-managed queue. */
    public var maxQueue:Int = 8;

    /** Warning threshold, as a fraction from 0.0 to 1.0. */
    public var warningMemory:Float = 0.80;

    /** Critical threshold, as a fraction from 0.0 to 1.0. */
    public var criticalMemory:Float = 0.92;

    /** Memory ratio must fall to or below this value before recovery. */
    public var recoveryMemory:Float = 0.70;

    /** Memory values supplied by the host, in bytes. */
    public var memoryUsed:Float = 0;
    public var memoryAvailable:Float = 0;

    public var queueSize(default, null):Int = 0;
    public var processedFrames(default, null):Int = 0;
    public var rejectedFrames(default, null):Int = 0;

    public var onPause:Void->Void;
    public var onResume:Void->Void;
    public var onStateChange:GuardState->Void;
    public var onError:String->Void;

    var pauseRequested:Bool = false;
    var errorMessage:String = "";

    public function new() {
        if (instance == null) {
            instance = this;
        }
    }

    /**
     * Supply current process/system memory measurements from a platform
     * adapter. Values must use the same unit (normally bytes).
     */
    public function updateMemory(used:Float, available:Float):Void {
        if (state == ERROR || used < 0 || available < 0) return;

        memoryUsed = used;
        memoryAvailable = available;

        var total:Float = used + available;
        if (total <= 0) return;

        var ratio:Float = used / total;

        if (ratio >= criticalMemory) {
            protect("Critical memory pressure");
        } else if (ratio >= warningMemory) {
            if (state == NORMAL) changeState(WARNING);
        } else if (state == WARNING) {
            changeState(NORMAL);
        }

        checkRecovery();
    }

    /** Returns true if another frame may enter the renderer's queue. */
    public function canAcceptFrame():Bool {
        if (state == ERROR || state == PROTECTED || state == RECOVERING) {
            rejectedFrames++;
            return false;
        }

        if (queueSize >= maxQueue) {
            rejectedFrames++;
            protect("Frame queue limit reached");
            return false;
        }

        return true;
    }

    /** Call before adding a frame to the real queue. */
    public function frameQueued():Bool {
        if (!canAcceptFrame()) return false;

        queueSize++;
        return true;
    }

    /**
     * Call once when a queued frame has completely finished processing,
     * including any required write/encode operation represented by the queue.
     */
    public function frameProcessed():Void {
        if (queueSize <= 0) return;

        queueSize--;
        processedFrames++;
        checkRecovery();
    }

    /** Enter protected state and ask the host renderer to stop accepting work. */
    public function protect(reason:String):Void {
        if (state == ERROR || state == PROTECTED) return;

        pauseRequested = true;
        changeState(PROTECTED);

        if (onPause != null) onPause();

        trace("[RenderingGuard] PROTECTED: " + reason);
    }

    /**
     * Move to RECOVERING when memory and queue conditions are acceptable.
     * The host must call confirmResume() after its renderer is ready.
     */
    public function checkRecovery():Void {
        if (state != PROTECTED) return;

        var total:Float = memoryUsed + memoryAvailable;
        if (total <= 0) return;

        var ratio:Float = memoryUsed / total;

        if (ratio > recoveryMemory || queueSize >= maxQueue) return;

        pauseRequested = false;
        changeState(RECOVERING);
    }

    /** Confirm that the host renderer has safely resumed. */
    public function confirmResume():Void {
        if (state != RECOVERING) return;

        changeState(NORMAL);
        if (onResume != null) onResume();

        trace("[RenderingGuard] Rendering resumed.");
    }

    /** Stop the pipeline after an unrecoverable error. */
    public function fail(reason:String):Void {
        if (state == ERROR) return;

        errorMessage = reason;
        pauseRequested = true;
        changeState(ERROR);

        if (onPause != null) onPause();
        if (onError != null) onError(reason);

        trace("[RenderingGuard] ERROR: " + reason);
    }

    /** Reset counters and state before starting a new render session. */
    public function reset():Void {
        queueSize = 0;
        memoryUsed = 0;
        memoryAvailable = 0;
        processedFrames = 0;
        rejectedFrames = 0;
        pauseRequested = false;
        errorMessage = "";
        changeState(NORMAL);
    }

    public function isPaused():Bool {
        return pauseRequested;
    }

    public function getError():String {
        return errorMessage;
    }

    function changeState(next:GuardState):Void {
        if (state == next) return;

        state = next;
        trace("[RenderingGuard] State: " + next);

        if (onStateChange != null) onStateChange(next);
    }
}
