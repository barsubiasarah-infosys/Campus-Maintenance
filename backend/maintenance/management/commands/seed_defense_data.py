from dataclasses import dataclass
from datetime import timedelta
from io import BytesIO
import random

from django.conf import settings
from django.core.files.base import ContentFile
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone
from PIL import Image, ImageDraw

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import (
    RequestAttachment,
    RequestComment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from maintenance.services import (
    acknowledge_request,
    create_comment,
    create_request,
    set_priority,
    transition_request,
)
from notifications.models import Notification

DEFENSE_CATEGORIES = [
    "Electrical",
    "Plumbing",
    "HVAC / Air Conditioning",
    "Carpentry & Furniture",
    "IT & Network",
    "Grounds & Janitorial",
    "Furniture",
    "Classroom",
    "Building/Structure",
    "IT Equipment",
    "Other",
]

DEFENSE_BUILDINGS = [
    {
        "code": "ADM",
        "name": "Administration Building",
        "rooms": [
            {"name": "Room 101 - Registrar", "floor": "1F"},
            {"name": "Room 102 - Cashier", "floor": "1F"},
            {"name": "Room 201 - Conference Room", "floor": "2F"},
            {"name": "Room 202 - Facilities Office", "floor": "2F"},
            {"name": "Ground Floor Main Lobby", "floor": "GF"},
        ],
    },
    {
        "code": "CEIT",
        "name": "CEIT Building",
        "rooms": [
            {"name": "CEIT 101 - Lecture Hall", "floor": "1F"},
            {"name": "CEIT 204 - Computer Laboratory A", "floor": "2F"},
            {"name": "CEIT 302 - Electronics Bench", "floor": "3F"},
            {"name": "CEIT Faculty Lounge", "floor": "2F"},
        ],
    },
    {
        "code": "CAS",
        "name": "CAS Building",
        "rooms": [
            {"name": "CAS 102 - Humanities Hall", "floor": "1F"},
            {"name": "CAS 201 - Audio-Visual Room", "floor": "2F"},
            {"name": "CAS 205 - Mathematics Center", "floor": "2F"},
            {"name": "CAS West Wing Restrooms", "floor": "1F"},
        ],
    },
    {
        "code": "CBDEM",
        "name": "CBDEM Building",
        "rooms": [
            {"name": "CBDEM 101 - Accounting Room", "floor": "1F"},
            {"name": "CBDEM 202 - Case Study Room", "floor": "2F"},
            {"name": "CBDEM 301 - Seminar Hall", "floor": "3F"},
            {"name": "CBDEM Dean's Office", "floor": "2F"},
        ],
    },
    {
        "code": "LIB",
        "name": "University Library",
        "rooms": [
            {"name": "Ground Floor Reading Area", "floor": "GF"},
            {"name": "Periodicals Section", "floor": "1F"},
            {"name": "Discussion Room A", "floor": "2F"},
            {"name": "Multimedia Center", "floor": "3F"},
            {"name": "Filipiniana Archive Room", "floor": "2F"},
        ],
    },
    {
        "code": "GYM",
        "name": "Gymnasium",
        "rooms": [
            {"name": "Main Basketball Court", "floor": "GF"},
            {"name": "Bleachers Section B", "floor": "2F"},
            {"name": "Sports Equipment Room", "floor": "GF"},
            {"name": "Athletes Locker & Showers", "floor": "GF"},
        ],
    },
    {
        "code": "SCILAB",
        "name": "Science Laboratory",
        "rooms": [
            {"name": "Analytical Chemistry Lab", "floor": "1F"},
            {"name": "Microbiology Prep Room", "floor": "2F"},
            {"name": "Physics Instrumentation Lab", "floor": "2F"},
            {"name": "Fume Hood Service Corridor", "floor": "1F"},
        ],
    },
    {
        "code": "STUCEN",
        "name": "Student Center",
        "rooms": [
            {"name": "Main Food Court Area", "floor": "GF"},
            {"name": "Student Council Office 2F", "floor": "2F"},
            {"name": "Multi-Purpose Activity Hall", "floor": "2F"},
            {"name": "Campus Clinic Waiting Bay", "floor": "1F"},
        ],
    },
    {
        "code": "ENGANX",
        "name": "Engineering Annex",
        "rooms": [
            {"name": "CAD Drafting Studio", "floor": "1F"},
            {"name": "Hydraulics Testing Bay", "floor": "GF"},
            {"name": "Machine Shop Floor", "floor": "GF"},
            {"name": "Rooftop Solar Array Deck", "floor": "RF"},
        ],
    },
    {
        "code": "DORM",
        "name": "Main Dormitory",
        "rooms": [
            {"name": "Ground Floor Study Lounge", "floor": "GF"},
            {"name": "North Wing Washroom", "floor": "1F"},
            {"name": "East Wing Hallway 2F", "floor": "2F"},
            {"name": "Utility Laundry Area", "floor": "GF"},
        ],
    },
    {
        "code": "SCI",
        "name": "Science Building",
        "rooms": [
            {"name": "Room 101 - Lecture Hall A", "floor": "1F"},
            {"name": "Room 102 - Chemistry Lab", "floor": "1F"},
            {"name": "Room 201 - Physics Lab", "floor": "2F"},
            {"name": "Room 301 - Biology Lab", "floor": "3F"},
        ],
    },
    {
        "code": "ENG",
        "name": "Engineering Building",
        "rooms": [
            {"name": "Room 101 - Drafting Studio", "floor": "1F"},
            {"name": "Room 102 - Electronics Lab", "floor": "1F"},
            {"name": "Room 201 - Computer Lab 1", "floor": "2F"},
            {"name": "Room 202 - Computer Lab 2", "floor": "2F"},
        ],
    },
]

DEFENSE_USERS = [
    # Core demo accounts (created only if missing; never overwritten if existing)
    ("admin@campusfix.test", "Elena", "Soriano", User.Role.ADMIN, "09171000001", "Facilities Management Office"),
    ("tech1@campusfix.test", "Marco", "Santos", User.Role.TECHNICIAN, "09171000002", "Electrical and Plumbing Unit"),
    ("tech2@campusfix.test", "Liza", "Reyes", User.Role.TECHNICIAN, "09171000003", "Carpentry and IT Support Unit"),
    ("requester1@campusfix.test", "Andrea", "Cruz", User.Role.REQUESTER, "09171000004", "College of Science"),
    ("requester2@campusfix.test", "Miguel", "Garcia", User.Role.REQUESTER, "09171000005", "College of Engineering"),
    ("requester3@campusfix.test", "Patricia", "Lim", User.Role.REQUESTER, "09171000006", "University Library"),
    # Additional specialist technicians (total 6 technicians)
    ("tech3@campusfix.test", "Danilo", "Bautista", User.Role.TECHNICIAN, "09172000101", "HVAC & Refrigeration Unit"),
    ("tech4@campusfix.test", "Marisol", "Flores", User.Role.TECHNICIAN, "09172000102", "Carpentry & Civil Works Unit"),
    ("tech5@campusfix.test", "Kenneth", "Dizon", User.Role.TECHNICIAN, "09172000103", "Campus IT & Network Support"),
    ("tech6@campusfix.test", "Ernesto", "Gomez", User.Role.TECHNICIAN, "09172000104", "Grounds & General Plumbing"),
    # Additional realistic Filipino requesters (students, faculty, staff — total 15 requesters)
    ("paolo.mendoza@campusfix.test", "Paolo", "Mendoza", User.Role.REQUESTER, "09173000201", "CEIT — Computer Science"),
    ("bea.villanueva@campusfix.test", "Bea", "Villanueva", User.Role.REQUESTER, "09173000202", "CAS — Humanities"),
    ("gabriel.torres@campusfix.test", "Gabriel", "Torres", User.Role.REQUESTER, "09173000203", "CBDEM — Accountancy"),
    ("clarisse.navarro@campusfix.test", "Clarisse", "Navarro", User.Role.REQUESTER, "09173000204", "Office of Student Affairs"),
    ("raphael.aquino@campusfix.test", "Raphael", "Aquino", User.Role.REQUESTER, "09173000205", "CEIT — Civil Engineering"),
    ("sofia.castillo@campusfix.test", "Sofia", "Castillo", User.Role.REQUESTER, "09173000206", "University Dormitory Council"),
    ("joshua.mercado@campusfix.test", "Joshua", "Mercado", User.Role.REQUESTER, "09173000207", "Sports & Athletics Office"),
    ("katrina.ocampo@campusfix.test", "Katrina", "Ocampo", User.Role.REQUESTER, "09173000208", "Science Laboratory Staff"),
    ("vincent.fernandez@campusfix.test", "Vincent", "Fernandez", User.Role.REQUESTER, "09173000209", "CAS — Mathematics"),
    ("camille.pascual@campusfix.test", "Camille", "Pascual", User.Role.REQUESTER, "09173000210", "Office of the Registrar"),
    ("angelo.ramos@campusfix.test", "Angelo", "Ramos", User.Role.REQUESTER, "09173000211", "Engineering Annex Staff"),
    ("bianca.delosreyes@campusfix.test", "Bianca", "Delos Reyes", User.Role.REQUESTER, "09173000212", "CBDEM — Economics"),
]

# Category -> preferred technician emails for realistic routing
CATEGORY_TECH_PREFS = {
    "Electrical": ["tech1@campusfix.test", "tech6@campusfix.test"],
    "Plumbing": ["tech1@campusfix.test", "tech6@campusfix.test"],
    "HVAC / Air Conditioning": ["tech3@campusfix.test", "tech1@campusfix.test"],
    "Carpentry & Furniture": ["tech4@campusfix.test", "tech2@campusfix.test"],
    "IT & Network": ["tech5@campusfix.test", "tech2@campusfix.test"],
    "Grounds & Janitorial": ["tech6@campusfix.test", "tech4@campusfix.test"],
}


@dataclass(frozen=True)
class TicketSpec:
    title: str
    description: str
    category: str
    building: str
    room_idx: int
    priority: str
    status: str
    days_ago: int
    ack_by_requester: bool = True
    has_evidence: bool = False
    escalate_priority: str | None = None
    review_note: str = ""
    work_note: str = ""
    completion_notes: str = ""


# 80 realistic campus maintenance tickets spread across 60 days, 12 buildings,
# all categories, all priorities, and every workflow status.
DEFENSE_TICKETS: list[TicketSpec] = [
    # --- Last 7 days (days_ago 0..6): 22 tickets across active & recently closed work ---
    TicketSpec(
        "Split-type AC leaking condensate onto Registrar counter",
        "Water is dripping steadily from the indoor air-conditioning blower unit above Window 3 onto document trays.",
        "HVAC / Air Conditioning", "ADM", 0, "urgent", "in_progress", 1,
        has_evidence=True,
        work_note="Cleared clogged PVC drain line and checking insulation sleeve for frost buildup.",
    ),
    TicketSpec(
        "Core network switch blinking amber in CEIT Lab A",
        "Workstations 12 to 24 lost wired campus LAN connectivity mid-lecture while the rack switch port indicator blinks amber.",
        "IT & Network", "CEIT", 1, "urgent", "assigned", 1,
        has_evidence=True,
        review_note="Confirmed outage affects scheduled laboratory exam tomorrow morning.",
    ),
    TicketSpec(
        "Sparking wall outlet near CAS Audio-Visual podium",
        "Brief blue sparks and burning odor noticed when plugging in the portable amplifier cord.",
        "Electrical", "CAS", 1, "urgent", "submitted", 0,
        has_evidence=True,
    ),
    TicketSpec(
        "Burst angle valve under North Wing washroom basin",
        "Water sprays continuously from the shutoff valve under the second sink; temporary bucket placed underneath.",
        "Plumbing", "DORM", 1, "high", "completed", 3,
        has_evidence=True,
        work_note="Shut off branch riser, removed corroded brass angle valve, and wrapped new PTFE tape.",
        completion_notes="Installed heavy-duty quarter-turn angle valve and verified zero leaks at full line pressure.",
    ),
    TicketSpec(
        "Detached metal hinges on CBDEM Seminar Hall double door",
        "Top and middle butt hinges on the right leaf pulled out of the jamb, causing the door to scrape the floor.",
        "Carpentry & Furniture", "CBDEM", 2, "high", "in_progress", 2,
        has_evidence=True,
        work_note="Removed door leaf safely and drilling larger anchors for heavier mortise hinge screws.",
    ),
    TicketSpec(
        "Overflowing storm drain outside Student Center food court",
        "Dry leaves and food wrappers blocked the trench grating, causing rainwater pooling along the covered walkway.",
        "Grounds & Janitorial", "STUCEN", 0, "medium", "closed", 5,
        ack_by_requester=True, has_evidence=True,
        work_note="Lifted cast-iron grates, cleared silt buildup, and flushed outlet pipe with high-pressure hose.",
        completion_notes="Storm trench cleared and disinfected; drainage flows freely during rain test.",
    ),
    TicketSpec(
        "Library Multimedia Center projector displays magenta tint",
        "Ceiling-mounted projector shows heavy purple color distortion and intermittently drops HDMI signal.",
        "IT & Network", "LIB", 3, "medium", "under_review", 1,
        has_evidence=True,
    ),
    TicketSpec(
        "Loose bleacher plank on Gymnasium Section B row 4",
        "Timber seating plank shifts noticeably when stepped on during PE classes.",
        "Carpentry & Furniture", "GYM", 1, "high", "completed", 4,
        has_evidence=True,
        work_note="Inspected carriage bolts beneath steel stringer and replaced two sheared fasteners.",
        completion_notes="Secured plank with galvanized carriage bolts and verified stability under load.",
    ),
    TicketSpec(
        "Fume hood exhaust fan vibrating loudly in Chemistry Lab",
        "Roof exhaust motor emits metallic knocking vibration whenever Fume Hood #2 damper opens above halfway.",
        "HVAC / Air Conditioning", "SCILAB", 0, "urgent", "assigned", 2,
        escalate_priority="urgent",
        review_note="Lab coordinator advised to suspend volatile reagent work until fan belt and bearings are inspected.",
    ),
    TicketSpec(
        "Two ceiling LED troffers out in Cashier waiting area",
        "Lights directly above the queuing benches remain unlit even after toggling the main panel switch.",
        "Electrical", "ADM", 1, "medium", "closed", 6,
        ack_by_requester=True,
        work_note="Tested LED driver output voltage; both ballasts failed from age.",
        completion_notes="Replaced two 40W LED panel drivers and confirmed uniform illumination across cashier lobby.",
    ),
    TicketSpec(
        "Machine shop hydraulic oil spill needs absorbent cleanup",
        "Minor hydraulic fitting weep left slippery residue beside Lathe Station 2 after afternoon fabrication.",
        "Grounds & Janitorial", "ENGANX", 2, "high", "closed", 4,
        ack_by_requester=False, has_evidence=True,
        work_note="Applied industrial oil absorbent granules, swept residue into hazardous waste bin, and degreased concrete.",
        completion_notes="Floor degreased, mopped dry, and verified slip-free surface.",
    ),
    TicketSpec(
        "CAS Humanities Hall microphone wall jack unresponsive",
        "XLR floor box input fails to route audio to house mixer before morning colloquium.",
        "IT & Network", "CAS", 0, "medium", "submitted", 0,
    ),
    TicketSpec(
        "Clogged urinal flushometer in Athletics locker room",
        "Sensor flushometer runs continuously for 45 seconds and basin drains slowly after team practice.",
        "Plumbing", "GYM", 3, "high", "under_review", 2,
        has_evidence=True,
    ),
    TicketSpec(
        "Broken study lounge chair backrest in Main Dormitory",
        "Welded bracket behind upholstered study chair snapped at the lower lumbar joint.",
        "Carpentry & Furniture", "DORM", 0, "low", "submitted", 1,
    ),
    TicketSpec(
        "CEIT Faculty Lounge AC remote unresponsive and blowing warm air",
        "Wall-mounted inverter unit runs fan only with compressor failing to engage.",
        "HVAC / Air Conditioning", "CEIT", 3, "medium", "assigned", 3,
    ),
    TicketSpec(
        "Campus Clinic emergency exit light battery dead",
        "Exit sign turns dark immediately whenever hallway lighting breaker is tested.",
        "Electrical", "STUCEN", 3, "high", "in_progress", 2,
        work_note="Disassembled fixture housing and measured zero volts across aged Ni-Cd pack.",
    ),
    TicketSpec(
        "CAD Drafting Studio ceiling tile water-stained and bowing",
        "One acoustic ceiling board above workstation row C shows fresh damp ring after last night's squall.",
        "Grounds & Janitorial", "ENGANX", 0, "medium", "submitted", 1,
        has_evidence=True,
    ),
    TicketSpec(
        "Wi-Fi access point offline on Library Discussion Room A",
        "Ceiling AP indicator LED is completely off; PoE cable drop may have unlatched in plenum.",
        "IT & Network", "LIB", 2, "high", "completed", 5,
        has_evidence=True,
        work_note="Re-terminated RJ45 keystone at wall patch panel and verified 802.3at PoE negotiation.",
        completion_notes="Access point back online broadcasting CampusWiFi with full throughput.",
    ),
    TicketSpec(
        "Slow floor drain odor in Science Prep Room",
        "Sulfurous sewer smell rises through dry floor trap every afternoon when exhaust fans run.",
        "Plumbing", "SCILAB", 1, "medium", "submitted", 2,
    ),
    TicketSpec(
        "Broken glass vision panel latch on CBDEM Accounting door",
        "Door closer latches inconsistently unless slammed forcefully, interrupting accounting quizzes.",
        "Carpentry & Furniture", "CBDEM", 0, "medium", "assigned", 3,
    ),
    TicketSpec(
        "Unstable folding podium wobbling in CAS Math Center",
        "Base leveling feet stripped threads, causing podium to rock while faculty write notes.",
        "Carpentry & Furniture", "CAS", 2, "low", "completed", 6,
        work_note="Removed stripped M8 glides and installed reinforced T-nuts inside base frame.",
        completion_notes="Fitted four new rubberized leveling feet; podium sits completely flush.",
    ),
    TicketSpec(
        "Overgrown bougainvillea branches brushing solar deck conduit",
        "Tall perimeter branches touch rooftop junction box mounting bracket on the east parapet.",
        "Grounds & Janitorial", "ENGANX", 3, "low", "under_review", 3,
    ),

    # --- Days 7..29 ago (this month / 30d window): 34 tickets ---
    TicketSpec(
        "Three hallway fluorescent fixtures flickering in East Wing 2F",
        "Ballast hum and rapid strobe effect along Dormitory East Wing 2F corridor outside Rooms 204–208.",
        "Electrical", "DORM", 2, "medium", "closed", 9,
        ack_by_requester=True, has_evidence=True,
        work_note="Swapped out aging magnetic ballasts and bypassed starters for direct-wire LED tubes.",
        completion_notes="Installed six T8 LED tubes across all three fixtures; corridor lighting is steady.",
    ),
    TicketSpec(
        "Dripping gooseneck faucet in Microbiology Prep Room",
        "Cold water tap drips nonstop even when turned firmly closed, wasting treated water.",
        "Plumbing", "SCILAB", 1, "medium", "closed", 11,
        ack_by_requester=True,
        work_note="Shut isolation valve and extracted worn ceramic cartridge from mixer body.",
        completion_notes="Replaced ceramic disc cartridge and aerator screen; faucet seals cleanly.",
    ),
    TicketSpec(
        "Window-type aircon rattling violently in CBDEM Case Study Room",
        "Compressor mount rubber grommets hardened, transmitting heavy vibration through aluminum sash.",
        "HVAC / Air Conditioning", "CBDEM", 1, "high", "closed", 12,
        ack_by_requester=True, has_evidence=True, escalate_priority="high",
        work_note="Pulled chassis out of sleeve, vacuumed evaporator fins, and installed new neoprene mounts.",
        completion_notes="Re-seated chassis with new vibration pads and cleaned filter; noise reduced dramatically.",
    ),
    TicketSpec(
        "Patch panel port 14 dead in CEIT Computer Lab A",
        "Instructor lectern Ethernet drop shows no link light despite known working laptop patch cable.",
        "IT & Network", "CEIT", 1, "high", "closed", 14,
        ack_by_requester=False,
        work_note="Toned cable run back to IDF cabinet and discovered punched-down wire break at port 14.",
        completion_notes="Re-punched Cat6 termination and certified gigabit link with Fluke cable tester.",
    ),
    TicketSpec(
        "Termite frass spotted along Filipiniana Archive skirting",
        "Fine wood dust accumulating beside lower walnut shelving bay near the north window.",
        "Grounds & Janitorial", "LIB", 4, "urgent", "closed", 15,
        ack_by_requester=True, has_evidence=True,
        work_note="Cleared archive books from bottom shelf, removed damaged pine trim, and applied termiticide barrier.",
        completion_notes="Treated infested perimeter strip, sealed wall joint, and replaced damaged baseboard trim.",
    ),
    TicketSpec(
        "Cracked glass louver blades in CAS West Wing Restroom",
        "Two top frosted glass blades broke off their clip tracks, leaving an exterior gap.",
        "Carpentry & Furniture", "CAS", 3, "medium", "closed", 16,
        ack_by_requester=True,
        work_note="Measured 6-inch frosted louver span and fabricated replacement blades from glazing stock.",
        completion_notes="Fitted two frosted glass blades and lubricated aluminum crank operator.",
    ),
    TicketSpec(
        "Breaker trips whenever two microwaves run in Food Court",
        "Branch circuit #4 trips after 30 seconds during peak lunch hour at Student Center stalls.",
        "Electrical", "STUCEN", 0, "urgent", "closed", 18,
        ack_by_requester=True, has_evidence=True,
        work_note="Measured 24A draw on shared 20A circuit; balanced appliance outlets across secondary subpanel.",
        completion_notes="Added dedicated 20A home-run outlet circuit for stall B and labeled breaker schedule.",
    ),
    TicketSpec(
        "Leaking roof flashing dripping onto Main Basketball Court",
        "Slow drip near north free-throw arc leaves slick wet spots whenever rain blows sideways.",
        "Plumbing", "GYM", 0, "urgent", "completed", 10,
        has_evidence=True, escalate_priority="urgent",
        work_note="Accessed high-bay truss catwalk, identified separated gutter seam, and dried galvanized channel.",
        completion_notes="Sealed gutter lap joint with elastomeric polyurethane membrane and tested with water spray.",
    ),
    TicketSpec(
        "CEIT Lecture Hall motorized screen stuck halfway down",
        "Wall toggle switch clicks but projection screen motor refuses to retract above whiteboard.",
        "Electrical", "CEIT", 0, "medium", "in_progress", 8,
        work_note="Tested wall switch continuity (OK); awaiting replacement 12uF tubular motor run capacitor.",
    ),
    TicketSpec(
        "Broken study table laminate edge in Periodicals Section",
        "2-meter PVC edge banding peeled back and sharp splintered particleboard catches student sleeves.",
        "Carpentry & Furniture", "LIB", 1, "low", "completed", 13,
        work_note="Trimmed damaged edging, sanded substrate flush, and applied contact cement.",
        completion_notes="Installed new oak-finish PVC edge band and rounded exposed corners.",
    ),
    TicketSpec(
        "CBDEM Dean's Office thermostat stuck at 26°C",
        "Digital wall controller touchscreen stays frozen and ignores temperature setpoint changes.",
        "HVAC / Air Conditioning", "CBDEM", 3, "medium", "closed", 19,
        ack_by_requester=True,
        work_note="Isolated VRF control bus, cleared controller fault code, and checked return air thermistor.",
        completion_notes="Replaced faulty wall thermostat faceplate and verified setpoint response down to 21°C.",
    ),
    TicketSpec(
        "Smartboard USB touch cable intermittent in Engineering Lab 1",
        "Interactive board loses touch calibration every few minutes when connected to lab PC.",
        "IT & Network", "ENG", 2, "medium", "completed", 9,
        work_note="Tested existing 10m passive USB run and observed voltage drop across wall conduit.",
        completion_notes="Replaced passive cable with active repeater USB 3.0 extension and recalibrated touch grid.",
    ),
    TicketSpec(
        "Blocked grease trap emitting odor behind Food Court",
        "Dishwashing greywater backs up slightly near floor cleanout behind concessionaire sink.",
        "Grounds & Janitorial", "STUCEN", 0, "high", "closed", 20,
        ack_by_requester=False, has_evidence=True,
        work_note="Pumped accumulated grease cake, scrubbed baffle plates, and flushed lateral line.",
        completion_notes="Grease trap serviced cleanly and enzyme dosing schedule updated.",
    ),
    TicketSpec(
        "Loose safety handrail anchor in Hydraulics Testing Bay",
        "Top steel post beside mezzanine stairs rocks slightly when gripped firmly.",
        "Carpentry & Furniture", "ENGANX", 1, "high", "closed", 22,
        ack_by_requester=True,
        work_note="Drilled out loose plastic wall plugs and vacuumed concrete anchor holes.",
        completion_notes="Anchored baseplate firmly with four 10mm steel expansion sleeve bolts.",
    ),
    TicketSpec(
        "Shower head valve leaking in Athletes Locker Room",
        "Valve stem packing drips continuously even with push-button metering handle released.",
        "Plumbing", "GYM", 3, "medium", "in_progress", 7,
        work_note="Shut off locker wing isolation valve and disassembled metering cartridge.",
    ),
    TicketSpec(
        "Broken keyboard tray rails on 4 terminals in CEIT Lab A",
        "Ball-bearing drawer slides jammed or bent, preventing trays from sliding out smoothly.",
        "Carpentry & Furniture", "CEIT", 1, "low", "closed", 24,
        ack_by_requester=True,
        work_note="Removed damaged 350mm slides across four adjacent computer carrels.",
        completion_notes="Installed four pairs of heavy-duty full-extension ball-bearing drawer rails.",
    ),
    TicketSpec(
        "Dimmer switch overheating in Conference Room 201",
        "Rotary wall dimmer plate feels noticeably warm after 40 minutes of full conference lighting.",
        "Electrical", "ADM", 2, "high", "completed", 8,
        has_evidence=True,
        work_note="Inspected 600W incandescent dimmer wired to inductive fluorescent load.",
        completion_notes="Replaced overloaded dimmer with 1000W LED-rated dimmer switch and checked box wiring.",
    ),
    TicketSpec(
        "Printer queue server offline in University Library",
        "Network print release kiosk on Ground Floor shows 'Host Unreachable' to central print queue.",
        "IT & Network", "LIB", 0, "high", "closed", 21,
        ack_by_requester=True,
        work_note="Assigned static DHCP reservation and replaced failing patch cord to floor switch.",
        completion_notes="Kiosk reconnected and verified print release jobs print cleanly from queue.",
    ),
    TicketSpec(
        "Air-conditioning filter grille sagging in Electronics Bench",
        "Plastic return-air grille latch snapped on one side, dangling 3 inches above workbench.",
        "HVAC / Air Conditioning", "CEIT", 2, "medium", "assigned", 7,
        review_note="Assigned to HVAC unit to prevent grille from falling onto bench equipment.",
    ),
    TicketSpec(
        "Main Lobby granite floor entrance mat recess chipped",
        "Beveled edge tile beside front swing door has sharp corner chip creating minor trip catch.",
        "Building/Structure", "ADM", 4, "medium", "in_progress", 10,
        has_evidence=True,
        work_note="Chiseled loose grout fragments and primed tile edge for epoxy mortar fill.",
    ),
    TicketSpec(
        "Moss buildup making Dormitory laundry ramp slippery",
        "Constant laundry drainage humidity caused green algae patch on concrete ramp incline.",
        "Grounds & Janitorial", "DORM", 3, "high", "completed", 11,
        has_evidence=True,
        work_note="Applied biodegradable algicide scrub and masked adjacent utility doorway.",
        completion_notes="Pressure-washed entire laundry ramp and applied anti-slip traction tape strips.",
    ),
    TicketSpec(
        "Broken projector ceiling mount locknut in Lecture Hall A",
        "Projector tilts slowly downward over a 2-hour lecture because pitch set-screw slips.",
        "IT Equipment", "SCI", 0, "medium", "closed", 25,
        ack_by_requester=True,
        work_note="Supported projector bracket, inspected stripped aluminum tilt thread.",
        completion_notes="Replaced worn tilt bolt with steel locking nut and lock washer; aligned screen.",
    ),
    TicketSpec(
        "Student Org Office 2F circuit outlet dead along east wall",
        "All three duplex receptacles on east partition lost power while ceiling lights stay on.",
        "Electrical", "STUCEN", 1, "medium", "assigned", 9,
    ),
    TicketSpec(
        "Physics Instrumentation Lab chilled water loop valve stiff",
        "Isolation gate valve seizes halfway when attempting to regulate cooling water to bench.",
        "Plumbing", "SCILAB", 2, "high", "completed", 14,
        work_note="Cleaned mineral scale around brass valve stem and applied food-grade silicone lubricant.",
        completion_notes="Replaced seized gate valve with stainless ball valve; smooth quarter-turn shutoff confirmed.",
    ),
    TicketSpec(
        "Missing acoustic baffle panel in Multi-Purpose Hall",
        "One wall-mounted fabric acoustic panel came loose from Velcro mounting cleats near stage left.",
        "Carpentry & Furniture", "STUCEN", 2, "low", "under_review", 8,
    ),
    TicketSpec(
        "Science Corridor fume exhaust indicator alarm beeping",
        "Low-airflow buzzer sounds intermittently despite exhaust blower spinning.",
        "HVAC / Air Conditioning", "SCILAB", 3, "high", "in_progress", 9,
        escalate_priority="high", has_evidence=True,
        work_note="Calibrating Magnehelic differential pressure sensor and checking belt tension.",
    ),
    TicketSpec(
        "Broken sliding window track roller in CAS Math Center",
        "Right aluminum window sash drags heavily and fails to latch flush.",
        "Building/Structure", "CAS", 2, "low", "closed", 26,
        ack_by_requester=False,
        work_note="Lifted sliding window sash out of sill channel and extracted crushed nylon rollers.",
        completion_notes="Installed new stainless-cased nylon rollers and realigned latch keeper.",
    ),
    TicketSpec(
        "Laboratory eyewash station foot treadle sticks down",
        "Emergency eyewash in Chemistry Lab stays slightly open after foot pedal release.",
        "Plumbing", "SCI", 1, "urgent", "closed", 17,
        ack_by_requester=True, has_evidence=True,
        work_note="Flushed sediment from stay-open ball valve linkage and lubricated return spring.",
        completion_notes="Replaced return spring and verified instant shutoff and full 15-minute flow compliance.",
    ),
    TicketSpec(
        "Router UPS battery beeping continuously in Engineering Annex",
        "Wall-mount network rack UPS in CAD Studio alarms every 5 seconds with fault LED lit.",
        "IT & Network", "ENGANX", 0, "high", "closed", 23,
        ack_by_requester=True,
        work_note="Performed load transfer to temporary surge bar and pulled swollen 12V 9Ah SLA battery.",
        completion_notes="Installed fresh 12V 9Ah battery, ran 10-minute simulated outage self-test successfully.",
    ),
    TicketSpec(
        "Gymnasium equipment room padlock hasp bent open",
        "Steel staple loop bent after jammed latch forced during intramurals setup.",
        "Carpentry & Furniture", "GYM", 2, "medium", "completed", 12,
        work_note="Ground off damaged mild-steel staple plate from door stile.",
        completion_notes="Bolted hardened steel hasp plate through door frame and verified smooth padlocking.",
    ),
    TicketSpec(
        "Loose ceiling fan canopy cover in Dormitory Study Lounge",
        "Plastic trim bell slid down suspension rod, exposing wire nut splice overhead.",
        "Electrical", "DORM", 0, "medium", "submitted", 7,
    ),
    TicketSpec(
        "Stagnant planter box puddles attracting mosquitoes near CAS",
        "Concrete planter drainage weep holes sealed by compacted soil beside CAS 102 entrance.",
        "Grounds & Janitorial", "CAS", 0, "medium", "completed", 16,
        work_note="Cleared blocked 25mm weep pipes with auger rod and added coarse gravel drainage layer.",
        completion_notes="Drained stagnant water, refreshed topsoil grade, and confirmed clear drainage.",
    ),
    TicketSpec(
        "Aircon condenser cage padlock rusted shut on Solar Deck",
        "Maintenance access gate to rooftop VRF condensers cannot be opened for filter service.",
        "HVAC / Air Conditioning", "ENGANX", 3, "low", "under_review", 12,
    ),
    TicketSpec(
        "Detached whiteboard marker tray in CBDEM Seminar Hall",
        "Aluminum chalk/marker rail snapped off two end rivets, bending downward at the middle.",
        "Carpentry & Furniture", "CBDEM", 2, "low", "assigned", 11,
    ),

    # --- Days 30..59 ago (historical analytics window): 24 tickets ---
    TicketSpec(
        "Main panel breaker thermal trip in Engineering Computer Lab 2",
        "40A sub-feeder breaker felt hot and tripped twice during full-class rendering session.",
        "Electrical", "ENG", 3, "urgent", "closed", 34,
        ack_by_requester=True, has_evidence=True, escalate_priority="urgent",
        work_note="Used thermal imaging camera and found oxidized lug terminal on phase A.",
        completion_notes="Replaced 40A bolt-on breaker, dressed copper busbar, and torqued lug to spec.",
    ),
    TicketSpec(
        "Rooftop water tank float valve stuck open above Dormitory",
        "Overflow telltale pipe pouring onto east roof deck continuously since midnight.",
        "Plumbing", "DORM", 2, "urgent", "closed", 36,
        ack_by_requester=True, has_evidence=True,
        work_note="Climbed cistern hatch and discovered punctured copper float ball.",
        completion_notes="Installed new brass mechanical float valve and stainless ball; verified level shutoff.",
    ),
    TicketSpec(
        "Split AC compressor capacitor failed in Facilities Office",
        "Outdoor condenser fan spins slowly without compressor startup in Room 202.",
        "HVAC / Air Conditioning", "ADM", 3, "high", "closed", 38,
        ack_by_requester=False,
        work_note="Tested dual run capacitor (measured 8uF vs rated 45+5uF).",
        completion_notes="Installed new 45+5uF run capacitor and measured normal 7.2A compressor draw.",
    ),
    TicketSpec(
        "Damaged floor tiles inside Student Council Office 2F",
        "Six 30x30cm vinyl tiles curled and cracked beside printer table.",
        "Carpentry & Furniture", "STUCEN", 1, "low", "closed", 40,
        ack_by_requester=True,
        work_note="Scraped brittle adhesive and leveled minor concrete unevenness.",
        completion_notes="Laid six matching vinyl composition tiles and rolled seams flat.",
    ),
    TicketSpec(
        "Campus fiber uplink SFP transceiver overheating in Library rack",
        "Multimedia Center switch logs high optical module temperature alarms every noon.",
        "IT & Network", "LIB", 3, "high", "closed", 42,
        ack_by_requester=True, has_evidence=True,
        work_note="Cleaned clogged rack intake mesh filter and inspected failing top exhaust fan.",
        completion_notes="Replaced rack 120mm exhaust fan and swapped SFP module; temp dropped from 74C to 46C.",
    ),
    TicketSpec(
        "Deep gutter cleaning required along Administration front facade",
        "Accumulated acacia pods caused rainwater spillover over main entrance canopy.",
        "Grounds & Janitorial", "ADM", 4, "medium", "closed", 44,
        ack_by_requester=False,
        work_note="Set up fiberglass extension ladder with spotter and scooped 4 sacks of leaf debris.",
        completion_notes="Cleaned 40m canopy gutter run and tested downspout flow.",
    ),
    TicketSpec(
        "Lab bench gas turret valve stiff in Analytical Chemistry Lab",
        "Bunsen burner needle valve #3 requires pliers to close completely.",
        "Plumbing", "SCILAB", 0, "urgent", "closed", 45,
        ack_by_requester=True, has_evidence=True,
        work_note="Isolated lab bench manifold and tested soap solution leak check.",
        completion_notes="Replaced bench gas turret assembly and passed pressure-drop leak verification.",
    ),
    TicketSpec(
        "Three lecture desks missing rubber glides in CEIT 101",
        "Exposed tubular steel desk legs scratch epoxy classroom floor when moved.",
        "Carpentry & Furniture", "CEIT", 0, "low", "closed", 47,
        ack_by_requester=True,
        work_note="Cleared jammed remnants of old plastic ferrules from chair legs.",
        completion_notes="Fitted twelve heavy-duty 22mm rubber leg caps across affected desks.",
    ),
    TicketSpec(
        "Emergency exit bulkhead lamp lens cracked in Biology Lab",
        "Polycarbonate cover damaged during cart transport; LEDs still illuminate.",
        "Electrical", "SCI", 3, "medium", "closed", 48,
        ack_by_requester=True,
        work_note="Ordered matching polycarbonate diffuser lens and checked gasket seal.",
        completion_notes="Installed new weather-resistant diffuser cover and tested backup battery.",
    ),
    TicketSpec(
        "Floor scrubber outlet GFCI tripping in Main Basketball Court",
        "Custodial 20A GFCI receptacle trips immediately under damp floor scrubber load.",
        "Electrical", "GYM", 0, "high", "closed", 50,
        ack_by_requester=False, has_evidence=True,
        work_note="Opened weatherproof box and found moisture condensation inside aged GFCI module.",
        completion_notes="Replaced GFCI outlet with outdoor-rated WR model and sealed in-use bubble cover.",
    ),
    TicketSpec(
        "Broken pneumatic door closer on Microbiology Prep Room",
        "Negative-pressure prep room door slams loudly and fails to latch smoothly.",
        "Carpentry & Furniture", "SCILAB", 1, "high", "closed", 52,
        ack_by_requester=True,
        work_note="Removed leaking hydraulic closer cylinder and matched mounting hole template.",
        completion_notes="Installed heavy-duty adjustable closer and tuned sweep/latch speeds cleanly.",
    ),
    TicketSpec(
        "HVAC chilled-water condensate pan overflowing in CBDEM 301",
        "Algae slime blocked pan drain port, wetting carpet tiles near podium.",
        "HVAC / Air Conditioning", "CBDEM", 2, "high", "closed", 54,
        ack_by_requester=True, has_evidence=True,
        work_note="Wet-vacuumed drain pan, flushed line with coil cleaner, and dried carpet edge.",
        completion_notes="Placed biocide condensate pan tablets and confirmed unobstructed drainage.",
    ),
    TicketSpec(
        "Corridor bulletin glass showcase hinge loose in CAS",
        "Sliding glass lock cylinder wobbles when unlocking notice case.",
        "Other", "CAS", 0, "low", "closed", 55,
        ack_by_requester=True,
        work_note="Tightened cam lock retaining nut and adjusted felt channel liner.",
        completion_notes="Showcase glides smoothly and locks securely.",
    ),
    TicketSpec(
        "Network wall jack faceplate cracked in Conference Room 201",
        "Dual RJ45 keystone plate smashed by conference credenza movement.",
        "IT & Network", "ADM", 2, "medium", "closed", 56,
        ack_by_requester=False,
        work_note="Inspected Cat6 modules inside wall box; keystones remained intact.",
        completion_notes="Mounted new brushed stainless 2-port faceplate and re-labeled ports A1/A2.",
    ),
    TicketSpec(
        "Pothole water puddle along Engineering Annex loading bay",
        "2-foot spalled concrete depression collects muddy runoff by Machine Shop rollup door.",
        "Grounds & Janitorial", "ENGANX", 2, "medium", "closed", 58,
        ack_by_requester=True, has_evidence=True,
        work_note="Chiseled square patch perimeter, swept dust, and brushed bonding agent.",
        completion_notes="Filled depression with rapid-set structural repair mortar and troweled smooth.",
    ),
    TicketSpec(
        "Broken projector bulb indicator solid red in Physics Lab",
        "Classroom projector powers off after 60 seconds with lamp replacement warning.",
        "IT Equipment", "SCI", 2, "high", "closed", 59,
        ack_by_requester=True,
        work_note="Allowed lamp housing to cool 20 minutes and extracted spent UHP lamp assembly.",
        completion_notes="Installed OEM lamp module, reset lamp timer hours, and verified bright projection.",
    ),
    TicketSpec(
        "Leaking flush tank flapper in Registrar staff comfort room",
        "Toilet tank refills every 3 minutes with faint trickle down bowl back.",
        "Plumbing", "ADM", 0, "low", "closed", 31,
        ack_by_requester=True,
        work_note="Drained cistern and observed warped silicone flapper seal.",
        completion_notes="Fitted universal 2-inch silicone flapper and calibrated float arm height.",
    ),
    TicketSpec(
        "Aircon remote holder torn off wall in Archive Room",
        "Plastic wall bracket pulled two drywall anchors out beside Archive light switch.",
        "Classroom", "LIB", 4, "low", "closed", 33,
        ack_by_requester=False,
        work_note="Filled old anchor holes with spackle and selected solid stud offset.",
        completion_notes="Mounted remote cradle with nylon toggle anchors cleanly.",
    ),
    TicketSpec(
        "Bench vise mounting bolt sheared in Electronics Bench 302",
        "4-inch bench vise pivots freely because front hex bolt snapped flush with table.",
        "Carpentry & Furniture", "CEIT", 2, "medium", "completed", 30,
        work_note="Extracted broken shank with screw extractor and drilled clean through-hole.",
        completion_notes="Mounted vise securely with M10 grade-8.8 bolt, fender washers, and locknut.",
    ),
    TicketSpec(
        "Exterior pathway bollard light knocked tilted near Student Center",
        "Landscaping mower bumped bollard #5, bending base flange slightly.",
        "Electrical", "STUCEN", 0, "medium", "in_progress", 32,
        has_evidence=True,
        work_note="Disconnected underground feeder safely at junction box and straightened flange.",
    ),
    TicketSpec(
        "Slow sink drain in Dormitory North Wing washroom",
        "Leftmost handwashing basin takes 2 minutes to drain during morning rush.",
        "Plumbing", "DORM", 1, "medium", "assigned", 35,
        escalate_priority="medium",
    ),
    TicketSpec(
        "Peeling acoustic foam tiles on Multimedia Center booth",
        "Three foam panels detached along upper back wall of audio editing booth.",
        "Building/Structure", "LIB", 3, "low", "under_review", 37,
    ),
    TicketSpec(
        "Broken window stay arm in CBDEM Case Study Room",
        "Casement window friction stay bent out of track, preventing closure against rain.",
        "Building/Structure", "CBDEM", 1, "high", "cancelled", 39,
        has_evidence=True,
    ),
    TicketSpec(
        "Damaged podium power strip cord strain relief in CAS AVR",
        "Outer rubber jacket pulled free from plug collar on lecturer podium strip.",
        "Electrical", "CAS", 1, "high", "rejected", 41,
        has_evidence=True,
    ),
]


KIND_PALETTE = {
    RequestAttachment.Kind.EVIDENCE: ((37, 52, 73), (59, 130, 246), "EVIDENCE PHOTO"),
    RequestAttachment.Kind.BEFORE: ((120, 53, 15), (245, 158, 11), "BEFORE REPAIR"),
    RequestAttachment.Kind.AFTER: ((20, 83, 45), (34, 197, 94), "AFTER REPAIR"),
}


def _build_realistic_jpeg(reference_no, kind, building_code, room_name, caption, when):
    bg, accent, label = KIND_PALETTE.get(
        kind, ((51, 65, 85), (148, 163, 184), "ATTACHMENT")
    )
    img = Image.new("RGB", (640, 420), color=bg)
    draw = ImageDraw.Draw(img)

    # Outer border + top header bar
    draw.rectangle([(0, 0), (639, 54)], fill=(15, 23, 42))
    draw.rectangle([(12, 12), (627, 407)], outline=accent, width=3)

    # Subtle diagnostic grid simulating inspection framing
    for x in range(80, 600, 120):
        draw.line([(x, 76), (x, 330)], fill=accent, width=1)
    for y in range(110, 330, 75):
        draw.line([(36, y), (604, y)], fill=accent, width=1)

    draw.rectangle([(36, 76), (260, 114)], fill=accent)
    draw.text((48, 88), label, fill=(255, 255, 255))

    draw.text((28, 20), f"CampusFix | {reference_no} | {building_code}", fill=(248, 250, 252))
    draw.text((36, 136), f"Location: {building_code} - {room_name[:52]}", fill=(226, 232, 240))
    draw.text((36, 174), caption[:68], fill=(255, 255, 255))
    if len(caption) > 68:
        draw.text((36, 196), caption[68:136], fill=(241, 245, 249))

    local_stamp = timezone.localtime(when).strftime("%Y-%m-%d %H:%M %Z")
    draw.rectangle([(24, 356), (615, 392)], fill=(15, 23, 42))
    draw.text((36, 368), f"Captured: {local_stamp}", fill=(203, 213, 225))

    buf = BytesIO()
    img.save(buf, format="JPEG", quality=80)
    return ContentFile(buf.getvalue(), name=f"{reference_no.lower()}_{kind}.jpg")


def _attach_photo(request_obj, *, kind, uploaded_by, room_name, caption, at):
    content = _build_realistic_jpeg(
        request_obj.reference_no,
        kind,
        request_obj.building.code,
        room_name,
        caption,
        at,
    )
    attachment = RequestAttachment.objects.create(
        request=request_obj,
        file=content,
        kind=kind,
        uploaded_by=uploaded_by,
    )
    RequestAttachment.objects.filter(pk=attachment.pk).update(created_at=at)
    attachment.created_at = at
    return attachment


def _add_work_log(request_obj, *, technician, notes, at):
    log = WorkLog.objects.create(
        request=request_obj,
        technician=technician,
        notes=notes,
    )
    WorkLog.objects.filter(pk=log.pk).update(created_at=at)
    log.created_at = at
    return log


class Command(BaseCommand):
    help = (
        "Idempotently seed rich university defense dataset (12 buildings, "
        "all maintenance categories, 20+ users, and 80 realistic requests) "
        "without altering existing demo passwords or user accounts."
    )

    def add_arguments(self, parser):
        parser.add_argument(
            "--force",
            action="store_true",
            help="Allow running even when DEBUG is False.",
        )

    def handle(self, *args, **options):
        if not settings.DEBUG and not options["force"]:
            raise CommandError(
                "seed_defense_data is disabled when DEBUG is False. Pass --force to override."
            )

        demo_password = (getattr(settings, "DEMO_PASSWORD", "") or "").strip()

        with transaction.atomic():
            categories = self._seed_categories()
            buildings, rooms_by_building = self._seed_buildings_and_rooms()
            users, created_users = self._seed_users(demo_password)

        created_tickets, skipped_tickets, uploaded_photos = self._seed_requests(
            users, categories, buildings, rooms_by_building
        )

        self.stdout.write(
            self.style.SUCCESS(
                "Defense seed complete: "
                f"{len(buildings)} buildings, "
                f"{sum(len(r) for r in rooms_by_building.values())} rooms, "
                f"{len(categories)} categories, "
                f"{len(users)} users ({created_users} new), "
                f"{created_tickets} defense tickets created ({skipped_tickets} already present), "
                f"{uploaded_photos} photos uploaded to storage."
            )
        )

    def _seed_categories(self):
        categories = {}
        for name in DEFENSE_CATEGORIES:
            category, _ = Category.objects.get_or_create(
                name=name,
                defaults={"is_active": True},
            )
            if not category.is_active:
                category.is_active = True
                category.save(update_fields=["is_active"])
            categories[name] = category
        return categories

    def _seed_buildings_and_rooms(self):
        buildings = {}
        rooms_by_building = {}
        for b_spec in DEFENSE_BUILDINGS:
            code = b_spec["code"].strip().upper()
            building = Building.objects.filter(code=code).first()
            if building is None:
                building = Building.objects.filter(name=b_spec["name"]).first()
            if building is None:
                building = Building.objects.create(
                    code=code,
                    name=b_spec["name"],
                    is_active=True,
                )
            elif not building.is_active:
                building.is_active = True
                building.save(update_fields=["is_active"])

            buildings[code] = building
            rooms_by_building[code] = []
            for r_spec in b_spec["rooms"]:
                room, _ = Room.objects.get_or_create(
                    building=building,
                    name=r_spec["name"],
                    defaults={
                        "floor": r_spec["floor"],
                        "is_active": True,
                    },
                )
                if not room.is_active:
                    room.is_active = True
                    room.save(update_fields=["is_active"])
                rooms_by_building[code].append(room)

        return buildings, rooms_by_building

    def _seed_users(self, demo_password):
        users = {}
        created_count = 0

        for email_raw, first_name, last_name, role, phone, department in DEFENSE_USERS:
            email = User.objects.normalize_email(email_raw)
            existing = User.objects.filter(email__iexact=email).first()
            if existing is not None:
                # Preserve existing passwords, active flags, and profile fields untouched.
                users[email] = existing
                continue

            if not demo_password:
                raise CommandError(
                    "DEMO_PASSWORD is required when creating new defense accounts. "
                    "Set DEMO_PASSWORD in environment before running seed_defense_data."
                )

            if role == User.Role.ADMIN:
                user = User.objects.create_superuser(
                    email=email,
                    password=demo_password,
                    first_name=first_name,
                    last_name=last_name,
                    phone=phone,
                    department=department,
                )
            else:
                user = User.objects.create_user(
                    email=email,
                    password=demo_password,
                    first_name=first_name,
                    last_name=last_name,
                    role=role,
                    phone=phone,
                    department=department,
                    is_active=True,
                )
            users[email] = user
            created_count += 1

        return users, created_count

    def _pick_admin(self, users):
        admin = users.get("admin@campusfix.test")
        if admin and admin.is_active and admin.role == User.Role.ADMIN:
            return admin
        fallback = User.objects.filter(role=User.Role.ADMIN, is_active=True).order_by("id").first()
        if fallback is None:
            raise CommandError("No active administrator account exists to triage seeded requests.")
        return fallback

    def _pick_technician(self, users, category_name, idx):
        preferred = CATEGORY_TECH_PREFS.get(category_name, [])
        pool = [
            users[e]
            for e in preferred
            if e in users and users[e].is_active and users[e].role == User.Role.TECHNICIAN
        ]
        if not pool:
            pool = [
                u
                for u in users.values()
                if u.is_active and u.role == User.Role.TECHNICIAN
            ]
        return pool[idx % len(pool)]

    def _seed_requests(self, users, categories, buildings, rooms_by_building):
        rng = random.Random(20261130)
        admin = self._pick_admin(users)
        requesters = [
            u
            for u in users.values()
            if u.is_active and u.role == User.Role.REQUESTER
        ]
        if not requesters:
            raise CommandError("At least one active requester account is required.")

        now = timezone.now()
        read_cutoff = now - timedelta(days=7)

        status_rank = {
            ServiceRequest.Status.SUBMITTED: 0,
            ServiceRequest.Status.CANCELLED: 0,
            ServiceRequest.Status.REJECTED: 1,
            ServiceRequest.Status.UNDER_REVIEW: 1,
            ServiceRequest.Status.ASSIGNED: 2,
            ServiceRequest.Status.IN_PROGRESS: 3,
            ServiceRequest.Status.COMPLETED: 4,
            ServiceRequest.Status.CLOSED: 5,
        }

        created_count = 0
        skipped_count = 0
        photos_uploaded = 0

        for idx, spec in enumerate(DEFENSE_TICKETS):
            building = buildings[spec.building]
            if ServiceRequest.objects.filter(title=spec.title, building=building).exists():
                skipped_count += 1
                continue

            room_list = rooms_by_building[spec.building]
            room = room_list[spec.room_idx % len(room_list)]
            category = categories[spec.category]
            requester = requesters[idx % len(requesters)]
            tech = self._pick_technician(users, spec.category, idx)
            target_level = status_rank[spec.status]

            # Build chronological timestamps bounded strictly in the past (<= now - 5m)
            base_hours_ago = spec.days_ago * 24 + rng.randint(10, 22)
            created_at = now - timedelta(hours=base_hours_ago)
            ceiling = now - timedelta(minutes=10)

            with transaction.atomic():
                req = create_request(
                    requester=requester,
                    category=category,
                    building=building,
                    room=room,
                    title=spec.title,
                    description=spec.description,
                    priority=spec.priority,
                    at=created_at,
                )

                if spec.has_evidence:
                    ev_time = min(created_at + timedelta(minutes=8), ceiling)
                    _attach_photo(
                        req,
                        kind=RequestAttachment.Kind.EVIDENCE,
                        uploaded_by=requester,
                        room_name=room.name,
                        caption=spec.title,
                        at=ev_time,
                    )
                    photos_uploaded += 1

                step_time = created_at

                if spec.status == ServiceRequest.Status.CANCELLED:
                    from maintenance.services import cancel_request

                    step_time = min(step_time + timedelta(hours=2), ceiling - timedelta(minutes=8))
                    req = cancel_request(
                        requester,
                        req,
                        "Withdrawn by requester after unit custodian adjusted hardware.",
                        at=step_time,
                    )
                elif target_level >= 1:
                    delta_h = 1.0 if spec.days_ago <= 3 else float(rng.randint(2, 6))
                    step_time = min(step_time + timedelta(hours=delta_h), ceiling - timedelta(minutes=8))
                    req = transition_request(
                        req,
                        ServiceRequest.Status.UNDER_REVIEW,
                        admin,
                        note=spec.review_note or f"Reviewed intake details for {building.code}.",
                        at=step_time,
                    )
                    if spec.status == ServiceRequest.Status.REJECTED:
                        from maintenance.services import reject_request

                        step_time = min(step_time + timedelta(hours=1), ceiling - timedelta(minutes=6))
                        req = reject_request(
                            admin,
                            req,
                            "Portable power strip belongs to department AV inventory; referred to AV office.",
                            at=step_time,
                        )

                if spec.escalate_priority and target_level >= 1:
                    step_time = min(step_time + timedelta(minutes=25), ceiling - timedelta(minutes=6))
                    req = set_priority(
                        req,
                        spec.escalate_priority,
                        admin,
                        note="Escalated priority based on campus safety and instructional impact.",
                        at=step_time,
                    )

                if target_level >= 2:
                    delta_h = 1.5 if spec.days_ago <= 3 else float(rng.randint(2, 6))
                    step_time = min(step_time + timedelta(hours=delta_h), ceiling - timedelta(minutes=5))
                    req = transition_request(
                        req,
                        ServiceRequest.Status.ASSIGNED,
                        admin,
                        technician=tech,
                        note=spec.review_note or f"Assigned to {tech.get_full_name()} ({tech.department}).",
                        at=step_time,
                    )

                if target_level >= 3:
                    delta_h = 2.0 if spec.days_ago <= 3 else float(rng.randint(2, 8))
                    step_time = min(step_time + timedelta(hours=delta_h), ceiling - timedelta(minutes=4))
                    req = transition_request(
                        req,
                        ServiceRequest.Status.IN_PROGRESS,
                        tech,
                        note="Arrived at location and started technical troubleshooting.",
                        at=step_time,
                    )
                    _attach_photo(
                        req,
                        kind=RequestAttachment.Kind.BEFORE,
                        uploaded_by=tech,
                        room_name=room.name,
                        caption=f"Pre-repair condition: {spec.title}",
                        at=min(step_time + timedelta(minutes=10), ceiling - timedelta(minutes=3)),
                    )
                    photos_uploaded += 1
                    _add_work_log(
                        req,
                        technician=tech,
                        notes=spec.work_note or "Isolated affected fixture and inspected parts.",
                        at=min(step_time + timedelta(minutes=20), ceiling - timedelta(minutes=3)),
                    )
                    if idx % 4 == 0:
                        create_comment(
                            tech,
                            req,
                            "Started on-site troubleshooting and verified affected unit.",
                            at=min(step_time + timedelta(minutes=25), ceiling - timedelta(minutes=3)),
                        )
                        create_comment(
                            requester,
                            req,
                            "Thanks for the update — please let us know once testing is done.",
                            at=min(step_time + timedelta(minutes=30), ceiling - timedelta(minutes=3)),
                        )

                if target_level >= 4:
                    # Vary resolution speed by priority for natural turnaround analytics
                    if spec.priority == ServiceRequest.Priority.URGENT:
                        work_hours = rng.uniform(2.0, 6.0)
                    elif spec.priority == ServiceRequest.Priority.HIGH:
                        work_hours = rng.uniform(4.0, 12.0)
                    else:
                        work_hours = rng.uniform(6.0, 22.0)

                    if spec.days_ago <= 3:
                        work_hours = min(work_hours, 4.0)

                    step_time = min(step_time + timedelta(hours=work_hours), ceiling - timedelta(minutes=2))
                    _attach_photo(
                        req,
                        kind=RequestAttachment.Kind.AFTER,
                        uploaded_by=tech,
                        room_name=room.name,
                        caption=f"Post-repair verification: {spec.title}",
                        at=min(step_time - timedelta(minutes=10), ceiling - timedelta(minutes=2)),
                    )
                    photos_uploaded += 1
                    _add_work_log(
                        req,
                        technician=tech,
                        notes="Verified safe operation after repair and cleared work zone.",
                        at=min(step_time - timedelta(minutes=5), ceiling - timedelta(minutes=2)),
                    )
                    req = transition_request(
                        req,
                        ServiceRequest.Status.COMPLETED,
                        tech,
                        completion_notes=(
                            spec.completion_notes
                            or "Completed repair, tested performance, and verified safe operation."
                        ),
                        at=step_time,
                    )

                if target_level >= 5:
                    ack_hours = 2.0 if spec.days_ago <= 5 else float(rng.randint(2, 16))
                    step_time = min(step_time + timedelta(hours=ack_hours), ceiling)
                    close_note = (
                        "Verified repaired on site and confirmed normal operation. Thank you!"
                        if spec.ack_by_requester
                        else "Closed after facilities supervisor post-repair verification."
                    )
                    if spec.ack_by_requester:
                        rating_choices = [5, 5, 4, 5, 3, 4, 5, 2, 4, 1]
                        feedback_map = {
                            5: "Prompt response and clean repair work.",
                            4: "Resolved neatly with clear communication.",
                            3: "Repair works as expected.",
                            2: "Fixed, but response took longer than hoped.",
                            1: "Delayed repair impacted scheduled classes.",
                        }
                        rating_val = rating_choices[idx % len(rating_choices)]
                        req = acknowledge_request(
                            req,
                            requester,
                            note=close_note,
                            rating=rating_val,
                            rating_feedback=feedback_map[rating_val],
                            at=step_time,
                        )
                    else:
                        req = transition_request(
                            req,
                            ServiceRequest.Status.CLOSED,
                            admin,
                            note=close_note,
                            at=step_time,
                        )

                # Mark historical notifications (> 7 days old) as read so unread badges stay realistic
                Notification.objects.filter(
                    request=req,
                    created_at__lt=read_cutoff,
                ).update(is_read=True)

            created_count += 1
            if created_count % 20 == 0:
                self.stdout.write(f"  ...seeded {created_count} defense tickets ({photos_uploaded} photos)")

        # Idempotent backfill for already-seeded defense databases
        if not RequestComment.objects.exists():
            sample_open = list(
                ServiceRequest.objects.filter(
                    status__in=[
                        ServiceRequest.Status.ASSIGNED,
                        ServiceRequest.Status.IN_PROGRESS,
                    ]
                )
                .select_related("requester", "technician")
                .order_by("id")[:6]
            )
            for req in sample_open:
                create_comment(
                    admin,
                    req,
                    "Please coordinate access with the building custodian before starting work.",
                )
                if req.technician is not None:
                    create_comment(
                        req.technician,
                        req,
                        "Acknowledged — bringing replacement parts to the room now.",
                    )

        if not ServiceRequest.objects.filter(rating__isnull=False).exists():
            acked_closed = list(
                ServiceRequest.objects.filter(
                    status=ServiceRequest.Status.CLOSED,
                    acknowledged_at__isnull=False,
                ).order_by("id")[:20]
            )
            rating_choices = [5, 5, 4, 5, 3, 4, 5, 2, 4, 1]
            for i, req in enumerate(acked_closed):
                rating_val = rating_choices[i % len(rating_choices)]
                ServiceRequest.objects.filter(pk=req.pk).update(
                    rating=rating_val,
                    rating_feedback="Confirmed completed repair and submitted rating.",
                    rated_at=req.acknowledged_at or req.closed_at or now,
                )

        return created_count, skipped_count, photos_uploaded
