package openlistlib;

public abstract class Openlistlib {
    static {
        go.Seq.touch();
        _init();
    }

    private static native void _init();
    public static native void forceDBSync();
    public static native String getOutboundIPString();
    public static native void init(Event event, LogCallback logCallback);
    public static native boolean isRunning(String url);
    public static native void setAdminPassword(String password);
    public static native void setConfigData(String dataDir);
    public static native void setConfigDebug(boolean debug);
    public static native void setConfigLogStd(boolean logStd);
    public static native void setConfigNoPrefix(boolean noPrefix);
    public static native void shutdown(long timeout);
    public static native void start();
    public static void touch() {}

    public static final class proxyEvent implements go.Seq.Proxy, Event {
        private final int refnum;

        public proxyEvent(int refnum) {
            this.refnum = refnum;
            go.Seq.trackGoRef(refnum, this);
        }

        @Override
        public int incRefnum() {
            go.Seq.incGoRef(this.refnum, this);
            return this.refnum;
        }

        @Override
        public native void onProcessExit(long code);

        @Override
        public native void onShutdown(String msg);

        @Override
        public native void onStartError(String title, String msg);
    }

    public static final class proxyLogCallback implements go.Seq.Proxy, LogCallback {
        private final int refnum;

        public proxyLogCallback(int refnum) {
            this.refnum = refnum;
            go.Seq.trackGoRef(refnum, this);
        }

        @Override
        public int incRefnum() {
            go.Seq.incGoRef(this.refnum, this);
            return this.refnum;
        }

        @Override
        public native void onLog(short level, long timestamp, String log);
    }
}
