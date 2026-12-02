package openlistlib;

public interface Event {
    void onProcessExit(long code);
    void onShutdown(String msg);
    void onStartError(String title, String msg);
}
