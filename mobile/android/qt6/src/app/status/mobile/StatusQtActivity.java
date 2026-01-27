package app.status.mobile;

import org.qtproject.qt.android.bindings.QtActivity;
import android.os.Build;
import android.os.Bundle;
import android.content.pm.PackageManager;
import androidx.core.splashscreen.SplashScreen;
import java.util.concurrent.atomic.AtomicBoolean;
import im.status.mobileui.PushNotificationHelper;

public class StatusQtActivity extends QtActivity {
    private static final AtomicBoolean splashShouldHide = new AtomicBoolean(false);
    
    // QTBUG-140897: Android 16 keyboard workaround
    // Remove this line when Qt 6.10+ fixes the issue, and delete Android16KeyboardWorkaround.java
    private Android16KeyboardWorkaround mKeyboardWorkaround;

    @Override
    public void onCreate(Bundle savedInstanceState) {
        // Initialize the status-go UI stub bridge early.
        // (In the service-based architecture this forwards to the separate status-go process.)
        StatusGoStub.setContext(this);
        StatusGoStub.ensureInitialized(this);

        // IMPORTANT: call super.onCreate() after starting/binding the service.
        // QtActivity may start the Qt (Nim) side during super.onCreate(), and the Nim
        // onboarding resume check queries the service immediately on startup.
        super.onCreate(savedInstanceState);
        
        if (Build.VERSION.SDK_INT >= 31) { // Android 12+
            SplashScreen splashScreen = SplashScreen.installSplashScreen(this);
            splashScreen.setKeepOnScreenCondition(() -> !splashShouldHide.get());
        }
        
        // QTBUG-140897: Install Android 16 keyboard workaround
        // Remove this line when Qt 6.10+ fixes the issue
        mKeyboardWorkaround = Android16KeyboardWorkaround.install(this);
    }

    @Override
    protected void onResume() {
        super.onResume();
        // Inform the status-go service that UI is visible so it can suppress OS notifications.
        StatusGoStub.setUiVisible(true);
    }

    @Override
    protected void onPause() {
        // Inform the status-go service that UI is no longer in foreground.
        StatusGoStub.setUiVisible(false);
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        // QTBUG-140897: Cleanup workaround resources
        // Remove this when Qt 6.10+ fixes the issue
        if (mKeyboardWorkaround != null) {
            mKeyboardWorkaround.cleanup();
            mKeyboardWorkaround = null;
        }

        super.onDestroy();
    }

    // Called from Qt via JNI when main window is visible
    public static void hideSplashScreen() {
        splashShouldHide.set(true);
    }
}
