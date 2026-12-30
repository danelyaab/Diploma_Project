package kz.movewell

import android.app.*
import android.content.Context
import android.content.pm.PackageManager
import android.database.sqlite.*
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.health.connect.*
import android.health.connect.datatypes.*
import android.os.Bundle
import android.os.OutcomeReceiver
import android.text.InputType
import android.widget.*
import java.time.*
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

// MoveWell Lab from the mobile module at d3e72c1. Use either this file or the original four files.
// Core.kt
data class Entry(val type: String, val minutes: Int, val time: OffsetDateTime, val id: Long = 0) {
    init {
        require(type.isNotBlank() && type.length <= 60) { "Enter an activity (1–60 characters)." }
        require(minutes in 1..1440) { "Enter 1–1440 whole minutes." }
    }
    val day get() = time.toLocalDate()
    fun label() = "$type · $minutes min · ${time.toLocalTime().truncatedTo(ChronoUnit.MINUTES)} · Manual"
}

object Sql {
    const val CREATE = """CREATE TABLE activity(
        id INTEGER PRIMARY KEY, type TEXT NOT NULL CHECK(length(trim(type))>0),
        minutes INTEGER NOT NULL CHECK(minutes BETWEEN 1 AND 1440),
        stamp TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'Manual', created TEXT DEFAULT CURRENT_TIMESTAMP)"""
    const val INSERT = "INSERT INTO activity(type,minutes,stamp) VALUES(?,?,?)"
    const val READ = "SELECT type,minutes,stamp,id FROM activity ORDER BY stamp DESC, id DESC"
}

fun week(today: LocalDate, rows: List<Entry>) =
    (0L..6L).associate { n ->
        val day = today.minusDays(n)
        day to rows.filter { it.day == day }.takeIf { it.isNotEmpty() }?.sumOf { it.minutes }
    }

enum class Access { GRANTED, DENIED, REVOKED, UNAVAILABLE, EMPTY }
fun access(available: Boolean, granted: Boolean, previouslyGranted: Boolean, rows: Int) = when {
    !available -> Access.UNAVAILABLE
    !granted -> if (previouslyGranted) Access.REVOKED else Access.DENIED
    rows == 0 -> Access.EMPTY
    else -> Access.GRANTED
}

data class Sample(val key: String, val start: Instant, val end: Instant, val steps: Long)
const val PREFIX = "mw-lab-v1-"
// Fixed IDs make repeated writes idempotent. No real health data.
fun fixture(anchor: Instant) = (1..20).map { n ->
    val start = anchor.minusSeconds((21L - n) * 120)
    Sample(PREFIX + n, start, start.plusSeconds(60), n.toLong())
}
data class Comparison(val rows: List<String>, val matches: Int, val extra: Int) {
    val pass get() = matches >= 19 && extra == 0
    val summary get() = "$matches/20 match · $extra unexpected · " + if(pass) "threshold met" else "review"
}
fun compare(expected: List<Sample>, received: List<Sample>): Comparison {
    require(expected.size == 20 && expected.map { it.key }.distinct().size == 20)
    // Exact repeats with stable IDs are safe. Conflicting values must be reviewed.
    val byKey = received.distinct().groupBy { it.key }
    val extra = byKey.keys.count { k -> expected.none { it.key == k } }
    var matches = 0
    val rows = expected.map { e ->
        val r = byKey[e.key]?.singleOrNull()
        val ok = r == e
        if (ok) matches++
        "${e.key},${e.start},${e.end},${e.steps},${r?.start ?: ""},${r?.end ?: ""},${r?.steps ?: ""},$ok"
    }
    return Comparison(rows, matches, extra)
}

// ActivityRepository.kt
class ActivityRepository(context: Context) : SQLiteOpenHelper(context, "manual.db", null, 1) {
    override fun onCreate(db: SQLiteDatabase) = db.execSQL(Sql.CREATE)
    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = error("Migration required")
    fun save(e: Entry) {
        val args = arrayOf<Any>(e.type.trim(), e.minutes, e.time.toString())
        if (e.id == 0L) writableDatabase.execSQL(Sql.INSERT, args)
        else writableDatabase.execSQL("UPDATE activity SET type=?,minutes=?,stamp=? WHERE id=?",args + e.id)
    }
    fun delete(id: Long) = writableDatabase.delete("activity","id=?",arrayOf(id.toString()))
    fun rows() = readableDatabase.rawQuery(Sql.READ,null).use { c ->
        buildList {
            while (c.moveToNext()) add(Entry(c.getString(0),c.getInt(1),
                OffsetDateTime.parse(c.getString(2)), c.getLong(3)))
        }
    }
}

// HealthDataPort.kt
interface HealthDataPort {
    fun ready(): Boolean
    fun permitted(): Boolean
    fun seed(data: List<Sample>, done: (String) -> Unit)
    fun read(done: (List<Sample>?, String) -> Unit)
    fun clean(done: (String) -> Unit)
}

class LabPort(private val ctx: Context) : HealthDataPort {
    val permissions = arrayOf("android.permission.health.READ_STEPS","android.permission.health.WRITE_STEPS")
    private val manager = runCatching { ctx.getSystemService(HealthConnectManager::class.java) }.getOrNull()
    override fun ready() = manager != null
    override fun permitted() = permissions.all { ctx.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    private fun <T> reply(fail: (String)->Unit, ok:(T)->Unit) =
        object: OutcomeReceiver<T,HealthConnectException> {
            override fun onResult(result:T) = ok(result)
            override fun onError(error:HealthConnectException) = fail("Provider error ${error.errorCode}")
        }
    override fun seed(data: List<Sample>, done: (String) -> Unit) {
        val records = data.map { s ->
            val meta = Metadata.Builder().setClientRecordId(s.key)
                .setRecordingMethod(Metadata.RECORDING_METHOD_MANUAL_ENTRY).build()
            StepsRecord.Builder(meta,s.start,s.end,s.steps).build()
        }
        manager!!.insertRecords(records, ctx.mainExecutor, reply(done) {
            done("Write accepted. Tap Compare to read back.")
        })
    }
    override fun read(done:(List<Sample>?,String)->Unit) {
        val end = Instant.now()
        val filter = TimeInstantRangeFilter.Builder().setStartTime(end.minusSeconds(86400)).setEndTime(end).build()
        val request = ReadRecordsRequestUsingFilters.Builder(StepsRecord::class.java)
            .addDataOrigins(DataOrigin.Builder().setPackageName(ctx.packageName).build())
            .setTimeRangeFilter(filter).setPageSize(100).build()
        manager!!.readRecords(request,ctx.mainExecutor,reply({done(null,it)}) { response ->
            val samples = response.records.mapNotNull { r ->
                val key = r.metadata.clientRecordId ?: return@mapNotNull null
                if (!key.startsWith(PREFIX)) return@mapNotNull null
                Sample(key,r.startTime,r.endTime,r.count)
            }
            done(samples,"")
        })
    }
    override fun clean(done:(String)->Unit) {
        val ids = (1..20).map { RecordIdFilter.fromClientRecordId(StepsRecord::class.java,PREFIX + it) }
        manager!!.deleteRecords(ids,ctx.mainExecutor,reply(done) { done("Delete request completed. Compare to verify EMPTY.") })
    }
}

// MainActivity.kt
private const val NOTICE = "Lab only • Use a clean test device with synthetic data. This experiment requests read and write access to Steps. Write adds 20 samples (210 steps) to Health Connect. Compare reads only MoveWell Lab samples. Remove them before uninstalling. Manual walks stay in local SQLite. No network permission."
class PrivacyActivity: Activity() {
    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        setContentView(TextView(this).apply { setPadding(48,80,48,48); textSize=19f; text=NOTICE })
    }
}
class MainActivity: Activity() {
    private val repo by lazy { ActivityRepository(this) }
    private val lab by lazy { LabPort(this) }
    private val prefs by lazy { getSharedPreferences("lab",0) }
    private lateinit var box: LinearLayout
    private val ink = "#103C39"
    private val green = "#086451"
    private val paper = "#F2F6F2"
    private val mint = "#CEF5D9"
    private var inLab = false
    private var busy = false
    private var report = ""
    private var comparison = ""
    private fun dp(n:Int) = (n*resources.displayMetrics.density).toInt()
    private fun card(hex:String) = GradientDrawable().apply {
        setColor(Color.parseColor(hex)); cornerRadius=dp(16).toFloat()
    }
    private fun layout() = LinearLayout.LayoutParams(-1,-2).also { it.bottomMargin=dp(10) }
    private fun line(s:String,size:Int=16,bg:String=paper,fg:String=ink):TextView {
        val v = TextView(this).apply {
            text=s; textSize=size.toFloat(); setTextColor(Color.parseColor(fg))
            if(size>=21) setTypeface(null,Typeface.BOLD)
            if(bg!=paper) { background=card(bg); setPadding(dp(16),dp(16),dp(16),dp(16)) }
        }
        box.addView(v,layout()); return v
    }
    private fun button(s:String,primary:Boolean=false,action:()->Unit) {
        box.addView(Button(this).apply {
            text=s; isAllCaps=false; textSize=16f; minHeight=dp(52)
            background=card(if(primary) green else "#FFFFFF")
            setTextColor(Color.parseColor(if(primary) "#FFFFFF" else green))
            setOnClickListener { action() }
        },layout())
    }
    private fun input(h:String,v:String,numeric:Boolean=false):EditText {
        val field=EditText(this).apply {
            hint=h; contentDescription=h; setText(v); setSingleLine()
            if(numeric) inputType=InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_SIGNED
        }
        box.addView(field,layout()); return field
    }
    private fun page(title:String) {
        window.statusBarColor=Color.parseColor(ink)
        box=LinearLayout(this).apply {
            orientation=LinearLayout.VERTICAL
            setPadding(dp(20),dp(22),dp(20),dp(28))
        }
        setContentView(ScrollView(this).apply { setBackgroundColor(Color.parseColor(paper)); addView(box) })
        line("MOVEWELL    /    ACTIVITY LAB",13)
        line(title,29)
    }
    override fun onCreate(state:Bundle?) { super.onCreate(state); home() }
    override fun onDestroy() { repo.close(); super.onDestroy() }
    private fun home() {
        inLab=false
        val rows=repo.rows()
        val today=LocalDate.now()
        val days=week(today,rows)
        page("Today")
        val total=days[today]?.let { "$it min" } ?: "No data"
        line("$total\nManual activity  ·  $today",22,ink,mint)
        button("+ Add activity",true) { form(null) }
        button("Health Connect lab") { report=""; showLab() }
        line("Last 7 days",22)
        val fmt=DateTimeFormatter.ofPattern("EEE, d MMM",java.util.Locale.ENGLISH)
        days.forEach { (date,sum) ->
            line(date.format(fmt)+"    /    "+(sum?.let { "$it min" } ?: "No data"),16,mint)
            rows.filter { it.day==date }.forEach { row -> button(row.label()) { form(row) } }
        }
        line("Tap a record to edit or delete it. Times use the offset saved at entry.",14)
        if(rows.any { it.day !in days }) line("Other dates",22)
        rows.filter { it.day !in days }.forEach { r -> button("${r.day} · ${r.label()}") { form(r) } }
    }
    private fun form(old:Entry?) {
        page(if(old==null) "New activity" else "Edit activity")
        line("Activity type")
        val type=input("Activity type",old?.type ?: "Walk")
        line("Duration in minutes")
        val minutes=input("Minutes",old?.minutes?.toString() ?: "",true)
        val time=old?.time ?: OffsetDateTime.now().truncatedTo(ChronoUnit.MINUTES)
        line("Start date and time · ${time.offset}")
        val date=input("Date",time.toLocalDate().toString())
        val clock=input("Time",time.toLocalTime().toString())
        val error=line("",15,paper,"#A32C21")
        button("Save activity",true) {
            val stamp=runCatching { OffsetDateTime.of(LocalDate.parse(date.text.toString()),
                LocalTime.parse(clock.text.toString()),time.offset) }.getOrNull()
            if(stamp==null) error.text="Use YYYY-MM-DD and HH:mm."
            else try {
                repo.save(Entry(type.text.toString().trim(),minutes.text.toString().toIntOrNull() ?: 0,stamp,old?.id ?: 0))
                home()
            } catch(e:IllegalArgumentException) { error.text=e.message }
        }
        button("Cancel") { home() }
        if(old!=null) button("Delete activity") {
            AlertDialog.Builder(this).setMessage("Delete this local record permanently?")
                .setNegativeButton("Cancel",null).setPositiveButton("Delete") {_,_->repo.delete(old.id);home()}.show()
        }
    }
    private fun remember() {
        if(lab.permitted()) prefs.edit().putBoolean("ever",true).apply()
    }
    override fun onResume() {
        super.onResume()
        if(inLab) { remember(); if(!lab.permitted()) report=""; showLab() }
    }
    private fun showLab() {
        inLab=true
        page("Health Connect")
        button("Back to activity") { home() }
        val allowed=lab.permitted()
        val status=if(!lab.ready() || !allowed) access(lab.ready(),allowed,prefs.getBoolean("ever",false),0).name
            else "Access allowed"
        line(status+"\n"+(if(busy) "Working…" else report),16,mint)
        line(NOTICE,15)
        if(!busy) {
            if(!allowed) button("Request Steps access",true) {
                runCatching { requestPermissions(lab.permissions,10) }.onFailure { finishLab("Cannot request access") }
            }
            if(allowed && lab.ready()) {
                button("Write 20 synthetic records",true) {
                    AlertDialog.Builder(this).setMessage("Only on an isolated test profile. Add 210 synthetic steps?")
                        .setNegativeButton("Cancel",null).setPositiveButton("Write") { _,_ ->
                            runLab {
                                val now=Instant.now().truncatedTo(ChronoUnit.MINUTES).epochSecond
                                val anchor=prefs.getLong("anchor",now)
                                prefs.edit().putLong("anchor",anchor).apply()
                                lab.seed(fixture(Instant.ofEpochSecond(anchor)),::finishLab)
                            }
                        }.show()
                }
                button("Compare") {
                    runLab {
                        lab.read { rows,err ->
                            if(rows==null) finishLab(err)
                            else if(rows.isEmpty()) finishLab("EMPTY · No data in the last 24 h")
                            else {
                                val ref=fixture(Instant.ofEpochSecond(prefs.getLong("anchor",0)))
                                val result=compare(ref,rows)
                                comparison="id,expected_start,expected_end,expected_steps,actual_start,actual_end,actual_steps,match\n"+result.rows.joinToString("\n")
                                finishLab("GRANTED · Health Connect · steps · UTC\n"+result.summary)
                            }
                        }
                    }
                }
                button("Remove lab samples") {
                    AlertDialog.Builder(this).setMessage("Remove only the 20 MoveWell test IDs?")
                        .setNegativeButton("Cancel",null).setPositiveButton("Remove") {_,_->
                            runLab { lab.clean { msg ->
                                if(msg.startsWith("Delete request")) prefs.edit().remove("anchor").apply()
                                finishLab(msg)
                            } }
                        }.show()
                }
                if(comparison.isNotEmpty()) line(comparison,13,"#FFFFFF").setTextIsSelectable(true)
            }
        }
    }
    private fun runLab(block:()->Unit) {
        if(busy) return
        busy=true; comparison=""; showLab()
        try { block() } catch(e:Exception) { finishLab("Unavailable · "+e.javaClass.simpleName) }
    }
    private fun finishLab(text:String) {
        busy=false; report=text
        if(inLab && !isDestroyed && !isFinishing) showLab()
    }
}
