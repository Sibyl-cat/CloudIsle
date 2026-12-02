package openlistlib;

public interface LogCallback {
    void onLog(short level, long timestamp, String log);
}
