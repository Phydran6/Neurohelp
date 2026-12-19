# Regeln fuer R8 im Release-Build (isMinifyEnabled in build.gradle.kts).
#
# Anlass: 0.3.0 und 0.3.1 sind auf jedem Android-Geraet beim Start sofort
# abgestuerzt, noch bevor eine Activity oder Flutter lief - deshalb ohne
# jede Meldung. R8 hatte den Konstruktor von WorkDatabase_Impl entfernt.
# WorkManager legt seine Datenbank beim Prozessstart per Reflexion an
# (androidx.startup.InitializationProvider), und das ging ins Leere:
#
#   NoSuchMethodException: androidx.work.impl.WorkDatabase_Impl.<init> []
#
# Die Bibliotheken bringen eigentlich eigene Regeln mit. Die greifen hier
# nicht verlaesslich, deshalb stehen die noetigen Regeln ausdruecklich da.
# Ob der Release-Build startet, prueft die CI auf einem Emulator
# (tool/ci/android_start_check.sh).

# Room: Die generierte Datenbank wird ueber ihren leeren Konstruktor erzeugt.
-keep class * extends androidx.room.RoomDatabase { <init>(); }

# WorkManager: Worker und InputMerger entstehen per Reflexion aus ihrem
# Klassennamen (UpdateWorker, InstallWorker).
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class * extends androidx.work.InputMerger { public <init>(); }
