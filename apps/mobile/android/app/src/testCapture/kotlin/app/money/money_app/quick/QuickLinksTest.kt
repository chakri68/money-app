package app.money.money_app.quick

import android.content.Intent
import app.money.money_app.BuildConfig
import app.money.money_app.Links
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.w3c.dom.Element

/**
 * The quick-add surfaces open their routes through the one link intent:
 * MainActivity, a VIEW of the link, NEW_TASK | CLEAR_TOP | SINGLE_TOP (warm:
 * onNewIntent on the running app). Shortcuts go through ShortcutActivity.
 */
class QuickLinksTest {

    private val android = "http://schemas.android.com/apk/res/android"

    private fun xml(path: String): Element =
        DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
            .newDocumentBuilder().parse(File(path)).documentElement

    private fun Element.children(tag: String): List<Element> {
        val nodes = getElementsByTagName(tag)
        return (0 until nodes.length).map { nodes.item(it) as Element }
    }

    @Test
    fun linksAreTheDartRoutesAndOurs() {
        // Dart: AddRoute(), AddRoute(direction: spent, cash: true), ReviewRoute() (routes_test.dart).
        assertEquals(listOf("money://add", "money://add?dir=out&cash=1", "money://review"), QuickLinks.ALL)
        for (l in QuickLinks.ALL) assertTrue(l, Links.isAppLink(l))
        assertEquals(QuickLinks.ALL.size, QuickLinks.ALL.map(QuickLinks::requestCode).toSet().size)
    }

    @Test
    fun theOneIntentTargetsMainActivityWarm() {
        assertEquals("app.money.money_app.MainActivity", Links.TARGET)
        for (flag in listOf(
            Intent.FLAG_ACTIVITY_NEW_TASK,
            Intent.FLAG_ACTIVITY_CLEAR_TOP,
            Intent.FLAG_ACTIVITY_SINGLE_TOP,
        )) {
            assertTrue(Links.OPEN_FLAGS and flag != 0)
        }
        // Never a cleared task: that would drop what is typed in a sheet.
        assertEquals(0, Links.OPEN_FLAGS and Intent.FLAG_ACTIVITY_CLEAR_TASK)
    }

    @Test
    fun shortcutsOpenTheQuickLinksThroughShortcutActivity() {
        val shortcuts = xml("src/capture/res/xml/shortcuts.xml").children("shortcut")
        val byId = shortcuts.associate { s ->
            val i = s.children("intent").single()
            assertEquals("android.intent.action.VIEW", i.getAttributeNS(android, "action"))
            assertEquals(ShortcutActivity::class.java.name, i.getAttributeNS(android, "targetClass"))
            // This build's own package, generated per variant (never a literal).
            assertEquals("@string/shortcut_package", i.getAttributeNS(android, "targetPackage"))
            s.getAttributeNS(android, "shortcutId") to i.getAttributeNS(android, "data")
        }
        assertEquals(mapOf("add" to QuickLinks.ADD, "cash" to QuickLinks.CASH, "review" to QuickLinks.REVIEW), byId)
    }

    @Test
    fun theShortcutPackageIsThisVariantsApplicationId() {
        // The resource Gradle generated for the variant under test (captureDebug
        // or captureRelease) names the id the APK is installed under.
        val buildType = if (BuildConfig.DEBUG) "debug" else "release"
        val dir = System.getProperty("money.buildDir") ?: error("money.buildDir not set")
        val values = xml("$dir/generated/res/resValues/capture/$buildType/values/gradleResValues.xml")
        val generated = values.children("string").single { it.getAttribute("name") == "shortcut_package" }
        assertEquals(BuildConfig.APPLICATION_ID, generated.textContent.trim())
    }

    @Test
    fun theCaptureManifestDeclaresEachSurface() {
        val app = xml("src/capture/AndroidManifest.xml").children("application").single()
        fun named(tag: String, name: String) = app.children(tag).single { it.getAttributeNS(android, "name") == name }

        val main = named("activity", ".MainActivity")
        assertEquals("@xml/shortcuts", main.children("meta-data").single().getAttributeNS(android, "resource"))
        val trampoline = named("activity", ".quick.ShortcutActivity")
        assertEquals("true", trampoline.getAttributeNS(android, "excludeFromRecents"))
        // Shortcuts start as this package: no other app may start it.
        assertEquals("false", trampoline.getAttributeNS(android, "exported"))
        assertTrue(trampoline.getAttributeNS(android, "taskAffinity").endsWith(".shortcut"))

        val widget = named("receiver", ".quick.MoneyWidget")
        // The widget host and the clock broadcasts are the system's.
        assertEquals("false", widget.getAttributeNS(android, "exported"))
        val actions = widget.children("action").map { it.getAttributeNS(android, "name") }
        assertTrue("android.appwidget.action.APPWIDGET_UPDATE" in actions)

        val tile = named("service", ".quick.AddPaymentTile")
        assertEquals("android.permission.BIND_QUICK_SETTINGS_TILE", tile.getAttributeNS(android, "permission"))
        assertEquals(
            listOf("android.service.quicksettings.action.QS_TILE"),
            tile.children("action").map { it.getAttributeNS(android, "name") },
        )
    }
}
