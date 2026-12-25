package will.neurohelp.help

import android.app.Application
import will.neurohelp.help.diagnostics.DiagnosticLog

/**
 * Die eigene Application-Klasse gibt es nur fuer das Fehlerprotokoll: Sie
 * ist das Frueheste, was von der App laeuft – vor jeder Activity und vor
 * Flutter. Was danach abstuerzt, steht im Protokoll (docs/DIAGNOSE.md).
 */
class NeurohelpApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        DiagnosticLog.install(this)
    }
}
