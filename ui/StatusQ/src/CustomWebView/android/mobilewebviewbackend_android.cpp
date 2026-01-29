#include "MobileWebView/mobilewebviewbackend.h"
#include "../common/mobilewebviewbackend_p.h"
#include "../common/origin_utils.h"

#ifdef Q_OS_ANDROID

#include <QDebug>
#include <QQuickWindow>
#include <QFile>
#include <QGuiApplication>
#include <QJniObject>
#include <QJniEnvironment>
#include <QtCore/private/qandroidextras_p.h>

// =============================================================================
// AndroidWebViewPrivate - Android-specific implementation
// =============================================================================

class AndroidWebViewPrivate : public MobileWebViewBackendPrivate
{
public:
    explicit AndroidWebViewPrivate(MobileWebViewBackend *q);
    ~AndroidWebViewPrivate() override;
    
    // Platform-specific implementations
    bool initNativeView() override;
    void loadUrlImpl(const QUrl &url) override;
    void loadHtmlImpl(const QString &html, const QUrl &baseUrl) override;
    void evaluateJavaScript(const QString &script) override;
    void updateNativeGeometry(const QRectF &rect) override;
    void updateNativeVisibility(bool visible) override;
    bool installBridgeImpl(const QString &ns, const QStringList &origins, 
                          const QString &invokeKey, const QString &webChannelScriptPath) override;
    void postMessageToJavaScript(const QString &json) override;
    void setupNativeViewImpl() override;
    
    // JNI helper methods
    void cleanupJni();
    jobject createWebView();
    void destroyWebView();
    
    // Callback handlers (called from JNI)
    void onWebMessageReceived(const QString &message, const QString &origin, bool isMainFrame);
    void onNavigationStarted();
    void onNavigationFinished(const QString &url);
    void onNavigationFailed();
    void onJavaScriptResult(const QString &result, const QString &error);
    
private:
    jobject m_webViewObject = nullptr;  // Global reference to Java StatusWebView
    jclass m_webViewClass = nullptr;
    
    // JNI method IDs (cached for performance)
    jmethodID m_loadUrlMethod = nullptr;
    jmethodID m_loadHtmlMethod = nullptr;
    jmethodID m_evaluateJavaScriptMethod = nullptr;
    jmethodID m_setGeometryMethod = nullptr;
    jmethodID m_setVisibleMethod = nullptr;
    jmethodID m_destroyMethod = nullptr;
    
    bool m_jniInitialized = false;
    QMutex m_jniMutex;  // Protect JNI calls
};

AndroidWebViewPrivate::AndroidWebViewPrivate(MobileWebViewBackend *q)
    : MobileWebViewBackendPrivate(q)
{
    initNativeView();
}

AndroidWebViewPrivate::~AndroidWebViewPrivate()
{
    cleanupJni();
}

bool AndroidWebViewPrivate::initNativeView()
{
    QJniEnvironment env;
    if (!env.isValid()) {
        qWarning() << "AndroidWebViewPrivate: Invalid JNI environment";
        return false;
    }

    // Load StatusWebView class
    jclass localClass = env->FindClass("org/status/StatusWebView");
    if (!localClass) {
        qWarning() << "AndroidWebViewPrivate: Failed to find StatusWebView class";
        env->ExceptionDescribe();
        env->ExceptionClear();
        return false;
    }

    m_webViewClass = static_cast<jclass>(env->NewGlobalRef(localClass));
    env->DeleteLocalRef(localClass);

    if (!m_webViewClass) {
        qWarning() << "AndroidWebViewPrivate: Failed to create global ref for StatusWebView class";
        return false;
    }

    // Create WebView object
    m_webViewObject = createWebView();
    if (!m_webViewObject) {
        qWarning() << "AndroidWebViewPrivate: Failed to create WebView object";
        return false;
    }

    // Cache method IDs
    m_loadUrlMethod = env->GetMethodID(m_webViewClass, "loadUrl", "(Ljava/lang/String;)V");
    m_loadHtmlMethod = env->GetMethodID(m_webViewClass, "loadHtml", "(Ljava/lang/String;Ljava/lang/String;)V");
    m_evaluateJavaScriptMethod = env->GetMethodID(m_webViewClass, "evaluateJavaScript", "(Ljava/lang/String;)V");
    m_setGeometryMethod = env->GetMethodID(m_webViewClass, "setGeometry", "(IIII)V");
    m_setVisibleMethod = env->GetMethodID(m_webViewClass, "setVisible", "(Z)V");
    m_destroyMethod = env->GetMethodID(m_webViewClass, "destroy", "()V");

    m_jniInitialized = true;
    return true;
}

void AndroidWebViewPrivate::cleanupJni()
{
    QMutexLocker locker(&m_jniMutex);
    
    if (m_webViewObject) {
        destroyWebView();
    }

    QJniEnvironment env;
    if (env.isValid()) {
        if (m_webViewClass) {
            env->DeleteGlobalRef(m_webViewClass);
            m_webViewClass = nullptr;
        }
    }

    m_jniInitialized = false;
}

jobject AndroidWebViewPrivate::createWebView()
{
    QJniEnvironment env;
    if (!env.isValid()) {
        return nullptr;
    }

    // Get Android context
    QJniObject activity = QNativeInterface::QAndroidApplication::context();
    if (!activity.isValid()) {
        qWarning() << "AndroidWebViewPrivate: Failed to get Android context";
        return nullptr;
    }

    // Get root view (will be needed to add WebView)
    QJniObject window = activity.callObjectMethod("getWindow", "()Landroid/view/Window;");
    QJniObject decorView = window.callObjectMethod("getDecorView", "()Landroid/view/View;");
    jobject rootView = decorView.object();

    // Create StatusWebView instance
    jmethodID constructor = env->GetMethodID(m_webViewClass, "<init>",
        "(Landroid/content/Context;JLandroid/view/ViewGroup;)V");
    
    if (!constructor) {
        qWarning() << "AndroidWebViewPrivate: Failed to find constructor";
        env->ExceptionDescribe();
        env->ExceptionClear();
        return nullptr;
    }

    jobject localObj = env->NewObject(m_webViewClass, constructor, 
                                      activity.object(), 
                                      reinterpret_cast<jlong>(this),
                                      rootView);
    
    if (!localObj) {
        qWarning() << "AndroidWebViewPrivate: Failed to create StatusWebView instance";
        env->ExceptionDescribe();
        env->ExceptionClear();
        return nullptr;
    }

    // Create global reference
    jobject globalObj = env->NewGlobalRef(localObj);
    env->DeleteLocalRef(localObj);

    // Get WebView and add to root view
    jmethodID getWebViewMethod = env->GetMethodID(m_webViewClass, "getWebView",
        "()Landroid/webkit/WebView;");
    if (getWebViewMethod) {
        jobject webView = env->CallObjectMethod(globalObj, getWebViewMethod);
        if (webView) {
            // Add to parent view
            jclass viewGroupClass = env->FindClass("android/view/ViewGroup");
            jmethodID addViewMethod = env->GetMethodID(viewGroupClass, "addView",
                "(Landroid/view/View;)V");
            if (addViewMethod) {
                env->CallVoidMethod(rootView, addViewMethod, webView);
            }
            env->DeleteLocalRef(webView);
            env->DeleteLocalRef(viewGroupClass);
        }
    }

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }

    return globalObj;
}

void AndroidWebViewPrivate::destroyWebView()
{
    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject) {
        return;
    }

    if (m_destroyMethod) {
        env->CallVoidMethod(m_webViewObject, m_destroyMethod);
    }

    env->DeleteGlobalRef(m_webViewObject);
    m_webViewObject = nullptr;

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

void AndroidWebViewPrivate::loadUrlImpl(const QUrl &url)
{
    QMutexLocker locker(&m_jniMutex);
    
    if (!m_jniInitialized) {
        qWarning() << "AndroidWebViewPrivate: JNI not initialized";
        return;
    }
    
    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject || !m_loadUrlMethod) {
        return;
    }

    jstring jUrl = env->NewStringUTF(url.toString().toUtf8().constData());
    env->CallVoidMethod(m_webViewObject, m_loadUrlMethod, jUrl);
    env->DeleteLocalRef(jUrl);

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

void AndroidWebViewPrivate::loadHtmlImpl(const QString &html, const QUrl &baseUrl)
{
    QMutexLocker locker(&m_jniMutex);
    
    if (!m_jniInitialized) {
        qWarning() << "AndroidWebViewPrivate: JNI not initialized";
        return;
    }
    
    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject || !m_loadHtmlMethod) {
        return;
    }

    jstring jHtml = env->NewStringUTF(html.toUtf8().constData());
    jstring jBaseUrl = env->NewStringUTF(baseUrl.toString().toUtf8().constData());
    env->CallVoidMethod(m_webViewObject, m_loadHtmlMethod, jHtml, jBaseUrl);
    env->DeleteLocalRef(jHtml);
    env->DeleteLocalRef(jBaseUrl);

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

void AndroidWebViewPrivate::evaluateJavaScript(const QString &script)
{
    QMutexLocker locker(&m_jniMutex);
    
    if (!m_jniInitialized) {
        qWarning() << "AndroidWebViewPrivate: JNI not initialized";
        return;
    }
    
    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject || !m_evaluateJavaScriptMethod) {
        return;
    }

    jstring jScript = env->NewStringUTF(script.toUtf8().constData());
    env->CallVoidMethod(m_webViewObject, m_evaluateJavaScriptMethod, jScript);
    env->DeleteLocalRef(jScript);

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

void AndroidWebViewPrivate::updateNativeGeometry(const QRectF &rect)
{
    QMutexLocker locker(&m_jniMutex);
    
    if (!m_jniInitialized || !m_nativeViewSetup) {
        return;
    }

    QQuickWindow *win = q_ptr->window();
    if (!win) {
        return;
    }

    QPointF scenePos = q_ptr->mapToScene(QPointF(0, 0));
    qreal itemWidth = rect.width();
    qreal itemHeight = rect.height();

    if (itemWidth <= 0 || itemHeight <= 0) {
        return;
    }
    
    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject || !m_setGeometryMethod) {
        return;
    }

    env->CallVoidMethod(m_webViewObject, m_setGeometryMethod, 
                       static_cast<int>(scenePos.x()), 
                       static_cast<int>(scenePos.y()),
                       static_cast<int>(itemWidth), 
                       static_cast<int>(itemHeight));

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

void AndroidWebViewPrivate::updateNativeVisibility(bool visible)
{
    QMutexLocker locker(&m_jniMutex);
    
    if (!m_jniInitialized) {
        return;
    }
    
    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject || !m_setVisibleMethod) {
        return;
    }

    bool shouldBeVisible = visible && m_nativeViewSetup;
    env->CallVoidMethod(m_webViewObject, m_setVisibleMethod, shouldBeVisible ? JNI_TRUE : JNI_FALSE);

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

bool AndroidWebViewPrivate::installBridgeImpl(const QString &ns, const QStringList &origins, 
                                               const QString &invokeKey, const QString &)
{
    if (!m_jniInitialized) {
        qWarning() << "AndroidWebViewPrivate: JNI not initialized";
        return false;
    }

    // Load bootstrap scripts from Qt resources
    QFile bootstrapPageFile(QStringLiteral(":/CustomWebView/js/bootstrap_page.js"));
    QString bootstrapPageScript;
    if (bootstrapPageFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        bootstrapPageScript = QString::fromUtf8(bootstrapPageFile.readAll());
        bootstrapPageScript.replace(QStringLiteral("%NS%"), ns);
        bootstrapPageFile.close();
    } else {
        qWarning() << "AndroidWebViewPrivate: Failed to load bootstrap_page.js";
    }

    QFile bootstrapBridgeFile(QStringLiteral(":/CustomWebView/js/bootstrap_bridge_android.js"));
    QString bootstrapBridgeScript;
    if (bootstrapBridgeFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        bootstrapBridgeScript = QString::fromUtf8(bootstrapBridgeFile.readAll());
        bootstrapBridgeScript.replace(QStringLiteral("%INVOKE_KEY%"), invokeKey);
        bootstrapBridgeFile.close();
    } else {
        qWarning() << "AndroidWebViewPrivate: Failed to load bootstrap_bridge_android.js";
    }

    // Load user scripts content
    QStringList scriptContents;
    for (const QVariant &scriptVariant : m_userScripts) {
        QString scriptPath;
        if (scriptVariant.canConvert<QVariantMap>()) {
            QVariantMap map = scriptVariant.toMap();
            scriptPath = map.value(QStringLiteral("path")).toString();
        } else {
            scriptPath = scriptVariant.toString();
        }
        
        if (!scriptPath.isEmpty()) {
            QFile file(scriptPath);
            if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
                scriptContents.append(QString::fromUtf8(file.readAll()));
                file.close();
            }
        }
    }

    // Call Java method to install bridge
    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject) {
        qWarning() << "AndroidWebViewPrivate: Invalid JNI environment or webview object";
        return false;
    }

    // Convert allowed origins to Java array
    jobjectArray jAllowedOrigins = env->NewObjectArray(origins.size(),
        env->FindClass("java/lang/String"), nullptr);
    for (int i = 0; i < origins.size(); ++i) {
        jstring jstr = env->NewStringUTF(origins[i].toUtf8().constData());
        env->SetObjectArrayElement(jAllowedOrigins, i, jstr);
        env->DeleteLocalRef(jstr);
    }

    // Convert user scripts to Java array
    jobjectArray jUserScripts = env->NewObjectArray(scriptContents.size(),
        env->FindClass("java/lang/String"), nullptr);
    for (int i = 0; i < scriptContents.size(); ++i) {
        jstring jstr = env->NewStringUTF(scriptContents[i].toUtf8().constData());
        env->SetObjectArrayElement(jUserScripts, i, jstr);
        env->DeleteLocalRef(jstr);
    }

    jstring jNamespace = env->NewStringUTF(ns.toUtf8().constData());
    jstring jInvokeKey = env->NewStringUTF(invokeKey.toUtf8().constData());
    jstring jBootstrapPage = env->NewStringUTF(bootstrapPageScript.toUtf8().constData());
    jstring jBootstrapBridge = env->NewStringUTF(bootstrapBridgeScript.toUtf8().constData());

    jmethodID installMethod = env->GetMethodID(m_webViewClass, "installMessageBridge",
        "(Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V");
    
    bool success = false;
    if (installMethod) {
        env->CallVoidMethod(m_webViewObject, installMethod, jNamespace, 
                           jAllowedOrigins, jInvokeKey, jUserScripts,
                           jBootstrapPage, jBootstrapBridge);
        success = true;
    }

    env->DeleteLocalRef(jNamespace);
    env->DeleteLocalRef(jInvokeKey);
    env->DeleteLocalRef(jBootstrapPage);
    env->DeleteLocalRef(jBootstrapBridge);
    env->DeleteLocalRef(jAllowedOrigins);
    env->DeleteLocalRef(jUserScripts);

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
        return false;
    }

    return success;
}

void AndroidWebViewPrivate::postMessageToJavaScript(const QString &json)
{
    if (!m_jniInitialized) {
        qWarning() << "AndroidWebViewPrivate: JNI not initialized";
        return;
    }

    QJniEnvironment env;
    if (!env.isValid() || !m_webViewObject) {
        return;
    }

    jstring jJson = env->NewStringUTF(json.toUtf8().constData());
    jmethodID method = env->GetMethodID(m_webViewClass, "postMessageToJavaScript",
        "(Ljava/lang/String;)V");
    
    if (method) {
        env->CallVoidMethod(m_webViewObject, method, jJson);
    }

    env->DeleteLocalRef(jJson);

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
}

void AndroidWebViewPrivate::setupNativeViewImpl()
{
    if (!m_jniInitialized) {
        return;
    }

    QQuickWindow *win = q_ptr->window();
    if (!win) {
        qWarning() << "AndroidWebViewPrivate::setupNativeViewImpl: no window";
        return;
    }

    // WebView is already created in initNativeView, just mark as setup
    m_nativeViewSetup = true;
    updateNativeVisibility(q_ptr->isVisible());
    updateNativeGeometry(QRectF(0, 0, q_ptr->width(), q_ptr->height()));
}

// Callback handlers
void AndroidWebViewPrivate::onWebMessageReceived(const QString &message, const QString &origin, bool isMainFrame)
{
    emit q_ptr->webMessageReceived(message, origin, isMainFrame);
}

void AndroidWebViewPrivate::onNavigationStarted()
{
    setLoading(true);
    setLoaded(false);
}

void AndroidWebViewPrivate::onNavigationFinished(const QString &url)
{
    setLoading(false);
    setLoaded(true);
    updateUrlState(QUrl(url));
}

void AndroidWebViewPrivate::onNavigationFailed()
{
    setLoading(false);
    setLoaded(false);
}

void AndroidWebViewPrivate::onJavaScriptResult(const QString &result, const QString &error)
{
    QVariant qResult;
    if (error.isEmpty() && !result.isEmpty()) {
        qResult = result;
    }
    emit q_ptr->javaScriptResult(qResult, error);
}

// =============================================================================
// Factory function for Android
// =============================================================================

MobileWebViewBackendPrivate *createPlatformBackend(MobileWebViewBackend *q)
{
    return new AndroidWebViewPrivate(q);
}

// =============================================================================
// JNI callback implementations
// =============================================================================

extern "C" {

JNIEXPORT void JNICALL
Java_org_status_StatusWebView_nativeOnWebMessageReceived(JNIEnv *env, jobject obj, 
                                                         jlong nativePtr, jstring message, 
                                                         jstring origin, jboolean isMainFrame)
{
    if (nativePtr == 0) return;
    
    AndroidWebViewPrivate *backend = reinterpret_cast<AndroidWebViewPrivate*>(nativePtr);
    const char *msgChars = env->GetStringUTFChars(message, nullptr);
    const char *originChars = env->GetStringUTFChars(origin, nullptr);
    
    QString qMessage = QString::fromUtf8(msgChars);
    QString qOrigin = QString::fromUtf8(originChars);
    
    env->ReleaseStringUTFChars(message, msgChars);
    env->ReleaseStringUTFChars(origin, originChars);
    
    QMetaObject::invokeMethod(backend->q_ptr, [backend, qMessage, qOrigin, isMainFrame]() {
        backend->onWebMessageReceived(qMessage, qOrigin, isMainFrame == JNI_TRUE);
    }, Qt::QueuedConnection);
}

JNIEXPORT void JNICALL
Java_org_status_StatusWebView_nativeOnNavigationStarted(JNIEnv *env, jobject obj, jlong nativePtr)
{
    if (nativePtr == 0) return;
    
    AndroidWebViewPrivate *backend = reinterpret_cast<AndroidWebViewPrivate*>(nativePtr);
    QMetaObject::invokeMethod(backend->q_ptr, [backend]() {
        backend->onNavigationStarted();
    }, Qt::QueuedConnection);
}

JNIEXPORT void JNICALL
Java_org_status_StatusWebView_nativeOnNavigationFinished(JNIEnv *env, jobject obj, 
                                                        jlong nativePtr, jstring url)
{
    if (nativePtr == 0) return;
    
    AndroidWebViewPrivate *backend = reinterpret_cast<AndroidWebViewPrivate*>(nativePtr);
    const char *urlChars = env->GetStringUTFChars(url, nullptr);
    QString qUrl = QString::fromUtf8(urlChars);
    env->ReleaseStringUTFChars(url, urlChars);
    
    QMetaObject::invokeMethod(backend->q_ptr, [backend, qUrl]() {
        backend->onNavigationFinished(qUrl);
    }, Qt::QueuedConnection);
}

JNIEXPORT void JNICALL
Java_org_status_StatusWebView_nativeOnNavigationFailed(JNIEnv *env, jobject obj, jlong nativePtr)
{
    if (nativePtr == 0) return;
    
    AndroidWebViewPrivate *backend = reinterpret_cast<AndroidWebViewPrivate*>(nativePtr);
    QMetaObject::invokeMethod(backend->q_ptr, [backend]() {
        backend->onNavigationFailed();
    }, Qt::QueuedConnection);
}

JNIEXPORT void JNICALL
Java_org_status_StatusWebView_nativeOnJavaScriptResult(JNIEnv *env, jobject obj, 
                                                      jlong nativePtr, jstring result, jstring error)
{
    if (nativePtr == 0) return;
    
    AndroidWebViewPrivate *backend = reinterpret_cast<AndroidWebViewPrivate*>(nativePtr);
    const char *resultChars = env->GetStringUTFChars(result, nullptr);
    const char *errorChars = env->GetStringUTFChars(error, nullptr);
    
    QString qResult = QString::fromUtf8(resultChars);
    QString qError = QString::fromUtf8(errorChars);
    
    env->ReleaseStringUTFChars(result, resultChars);
    env->ReleaseStringUTFChars(error, errorChars);
    
    QMetaObject::invokeMethod(backend->q_ptr, [backend, qResult, qError]() {
        backend->onJavaScriptResult(qResult, qError);
    }, Qt::QueuedConnection);
}

} // extern "C"

#endif // Q_OS_ANDROID
