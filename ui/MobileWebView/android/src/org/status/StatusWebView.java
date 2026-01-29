package org.status;

import android.content.Context;
import android.graphics.Rect;
import android.util.Log;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.ConsoleMessage;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.WebSettings;
import android.net.Uri;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicLong;

/**
 * StatusWebView - Native Android WebView wrapper for Qt integration
 * Provides QWebChannel bridge, user script injection, and origin validation
 */
public class StatusWebView {
    private static final String TAG = "StatusWebView";
    
    private WebView mWebView;
    private Context mContext;
    private long mNativePtr;  // Pointer to C++ AndroidWebViewBackend
    private ViewGroup mRootView;
    
    // Bridge configuration
    private String mBridgeNamespace = "qt";
    private String mInvokeKey = "";
    private List<String> mAllowedOrigins = new ArrayList<>();
    private List<String> mUserScripts = new ArrayList<>();
    private String mBootstrapPageScript = "";
    private String mBootstrapBridgeScript = "";
    private Map<Long, String> mPendingJsCallbacks = new HashMap<>();
    private AtomicLong mCallbackIdCounter = new AtomicLong(0);
    
    // Navigation state
    private boolean mBridgeInstalled = false;
    private String mPendingUrl = null;
    
    /**
     * Constructor - creates and initializes WebView
     */
    public StatusWebView(Context context, long nativePtr, ViewGroup rootView) {
        mContext = context;
        mNativePtr = nativePtr;
        mRootView = rootView;
        
        Log.d(TAG, "StatusWebView created with nativePtr: " + nativePtr);
        
        // Create WebView on UI thread
        mWebView = new WebView(context);
        setupWebView();
    }
    
    /**
     * Initialize WebView settings and clients
     */
    private void setupWebView() {
        WebSettings settings = mWebView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(true);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE);
        
        // Enable debugging
        WebView.setWebContentsDebuggingEnabled(true);
        
        // Set WebViewClient for navigation callbacks
        mWebView.setWebViewClient(new StatusWebViewClient());
        
        // Set WebChromeClient for console messages
        mWebView.setWebChromeClient(new StatusWebChromeClient());
        
        // Add to view hierarchy (initially hidden)
        mWebView.setVisibility(View.GONE);
        
        // JavaScript interface for QWebChannel bridge
        mWebView.addJavascriptInterface(new StatusBridge(), "StatusBridge");
    }
    
    /**
     * Install WebChannel message bridge with user scripts
     */
    public void installMessageBridge(String namespace, String[] allowedOrigins, 
                                     String invokeKey, String[] userScripts,
                                     String bootstrapPageScript, String bootstrapBridgeScript) {
        mBridgeNamespace = namespace;
        mInvokeKey = invokeKey;
        mAllowedOrigins.clear();
        for (String origin : allowedOrigins) {
            mAllowedOrigins.add(origin);
        }
        
        mUserScripts.clear();
        for (String script : userScripts) {
            mUserScripts.add(script);
        }
        
        // Store bootstrap scripts
        mBootstrapPageScript = bootstrapPageScript;
        mBootstrapBridgeScript = bootstrapBridgeScript;
        
        mBridgeInstalled = true;
        Log.d(TAG, "Message bridge installed: namespace=" + namespace + 
                   ", invokeKey=" + invokeKey + ", origins=" + mAllowedOrigins.size());
    }
    
    /**
     * Load URL in WebView
     */
    public void loadUrl(String url) {
        Log.d(TAG, "loadUrl: " + url);
        mPendingUrl = url;
        
        if (!mBridgeInstalled) {
            Log.w(TAG, "Bridge not installed, loading anyway");
        }
        
        mWebView.loadUrl(url);
    }
    
    /**
     * Load HTML content with base URL
     */
    public void loadHtml(String html, String baseUrl) {
        Log.d(TAG, "loadHtml: baseUrl=" + baseUrl);
        mPendingUrl = baseUrl;
        
        if (!mBridgeInstalled) {
            Log.w(TAG, "Bridge not installed, loading anyway");
        }
        
        mWebView.loadDataWithBaseURL(baseUrl, html, "text/html", "UTF-8", null);
    }
    
    /**
     * Evaluate JavaScript and notify result via callback
     */
    public void evaluateJavaScript(String script) {
        mWebView.evaluateJavascript(script, result -> {
            // Notify C++ layer
            nativeOnJavaScriptResult(mNativePtr, result != null ? result : "", "");
        });
    }
    
    /**
     * Post message to JavaScript WebChannel transport
     */
    public void postMessageToJavaScript(String json) {
        // Escape JSON for embedding in JavaScript
        String escapedJson = json.replace("\\", "\\\\")
                                 .replace("'", "\\'")
                                 .replace("\n", "\\n")
                                 .replace("\r", "\\r");
        
        // Deliver message to page world
        String deliverScript = String.format(
            "(function(ns, msg) {" +
            "  var t = window[ns] && window[ns].__deliverMessage;" +
            "  if (typeof t === 'function') {" +
            "    try { t(msg); return 'ok'; }" +
            "    catch (e) { console.error('[QtBridge] __deliverMessage error:', e); return 'error: ' + e.message; }" +
            "  } else {" +
            "    console.warn('[QtBridge] No __deliverMessage function');" +
            "    return 'no_transport';" +
            "  }" +
            "})('%s', '%s');",
            mBridgeNamespace, escapedJson
        );
        
        mWebView.evaluateJavascript(deliverScript, null);
    }
    
    /**
     * Set WebView geometry (x, y, width, height)
     */
    public void setGeometry(int x, int y, int width, int height) {
        ViewGroup.LayoutParams params = mWebView.getLayoutParams();
        if (params == null) {
            params = new ViewGroup.LayoutParams(width, height);
        } else {
            params.width = width;
            params.height = height;
        }
        mWebView.setLayoutParams(params);
        mWebView.setX(x);
        mWebView.setY(y);
    }
    
    /**
     * Set WebView visibility
     */
    public void setVisible(boolean visible) {
        mWebView.setVisibility(visible ? View.VISIBLE : View.GONE);
    }
    
    /**
     * Destroy WebView and cleanup
     */
    public void destroy() {
        if (mWebView != null) {
            mWebView.stopLoading();
            mWebView.destroy();
            mWebView = null;
        }
        mNativePtr = 0;
    }
    
    /**
     * Get WebView instance for adding to view hierarchy
     */
    public WebView getWebView() {
        return mWebView;
    }
    
    /**
     * JavaScript interface for Qt bridge
     */
    private class StatusBridge {
        /**
         * Called from JavaScript via StatusBridge.postMessage()
         */
        @JavascriptInterface
        public void postMessage(String message) {
            // Extract origin from current URL
            String currentUrl = mWebView.getUrl();
            String origin = extractOrigin(currentUrl);
            
            // Validate origin
            if (!isOriginAllowed(origin)) {
                Log.w(TAG, "Rejected message from disallowed origin: " + origin);
                return;
            }
            
            // Forward to C++ layer
            nativeOnWebMessageReceived(mNativePtr, message, origin, true);
        }
    }
    
    /**
     * WebViewClient for navigation callbacks
     */
    private class StatusWebViewClient extends WebViewClient {
        @Override
        public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
            Log.d(TAG, "onPageStarted: " + url);
            nativeOnNavigationStarted(mNativePtr);
            
            // Inject bridge scripts at document start
            if (mBridgeInstalled) {
                injectBridgeScripts();
            }
        }
        
        @Override
        public void onPageFinished(WebView view, String url) {
            Log.d(TAG, "onPageFinished: " + url);
            nativeOnNavigationFinished(mNativePtr, url);
        }
        
        @Override
        public void onReceivedError(WebView view, WebResourceRequest request, 
                                   WebResourceError error) {
            if (request.isForMainFrame()) {
                Log.e(TAG, "onReceivedError: " + error.getDescription());
                nativeOnNavigationFailed(mNativePtr);
            }
        }
        
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            // Allow navigation, but validate origin later
            return false;
        }
    }
    
    /**
     * WebChromeClient for console messages
     */
    private class StatusWebChromeClient extends WebChromeClient {
        @Override
        public boolean onConsoleMessage(ConsoleMessage consoleMessage) {
            Log.d(TAG, "Console [" + consoleMessage.messageLevel() + "]: " + 
                       consoleMessage.message() + " -- From line " +
                       consoleMessage.lineNumber() + " of " +
                       consoleMessage.sourceId());
            return true;
        }
    }
    
    /**
     * Inject bootstrap scripts and user scripts at document start
     */
    private void injectBridgeScripts() {
        // Inject bootstrap_page.js (with namespace substitution)
        if (!mBootstrapPageScript.isEmpty()) {
            mWebView.evaluateJavascript(mBootstrapPageScript, null);
        }
        
        // Inject bootstrap_bridge_android.js (with invokeKey substitution)
        if (!mBootstrapBridgeScript.isEmpty()) {
            mWebView.evaluateJavascript(mBootstrapBridgeScript, null);
        }
        
        // Inject user scripts
        for (String scriptContent : mUserScripts) {
            if (!scriptContent.isEmpty()) {
                mWebView.evaluateJavascript(scriptContent, null);
            }
        }
    }
    
    /**
     * Load bootstrap_page.js from resources
     */
    private String loadBootstrapPageScript() {
        return mBootstrapPageScript;
    }
    
    /**
     * Load bootstrap_bridge_android.js from resources
     */
    private String loadBootstrapBridgeScript() {
        return mBootstrapBridgeScript;
    }
    
    /**
     * Extract origin from URL (protocol://host:port)
     */
    private String extractOrigin(String url) {
        if (url == null || url.isEmpty()) {
            return "";
        }
        
        try {
            Uri uri = Uri.parse(url);
            String scheme = uri.getScheme();
            String host = uri.getHost();
            int port = uri.getPort();
            
            if (scheme == null || host == null) {
                return "";
            }
            
            StringBuilder origin = new StringBuilder();
            origin.append(scheme).append("://").append(host);
            
            // Only include port if non-standard
            if (port != -1 && port != 80 && port != 443) {
                origin.append(":").append(port);
            }
            
            return origin.toString();
        } catch (Exception e) {
            Log.e(TAG, "Failed to extract origin from URL: " + url, e);
            return "";
        }
    }
    
    /**
     * Check if origin is allowed (supports wildcards)
     */
    private boolean isOriginAllowed(String origin) {
        if (mAllowedOrigins.isEmpty()) {
            return false;
        }
        
        if (origin.isEmpty()) {
            return false;
        }
        
        // Check for exact match or wildcard
        if (mAllowedOrigins.contains(origin) || mAllowedOrigins.contains("*")) {
            return true;
        }
        
        // Check wildcard patterns (e.g., "*.example.com")
        for (String pattern : mAllowedOrigins) {
            if (pattern.contains("*")) {
                String regex = pattern.replace(".", "\\.").replace("*", ".*");
                if (origin.matches(regex)) {
                    return true;
                }
            }
        }
        
        return false;
    }
    
    // Native callback methods (implemented in C++)
    private native void nativeOnWebMessageReceived(long nativePtr, String message, 
                                                   String origin, boolean isMainFrame);
    private native void nativeOnNavigationStarted(long nativePtr);
    private native void nativeOnNavigationFinished(long nativePtr, String url);
    private native void nativeOnNavigationFailed(long nativePtr);
    private native void nativeOnJavaScriptResult(long nativePtr, String result, String error);
}
