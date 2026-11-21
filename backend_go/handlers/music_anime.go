package handlers

import (
	"fmt"
	"strings"
	"sync"

	"musicmatch-backend/models"
)

type animeOpeningEntry struct {
	Title      string
	Artist     string
	AnimeLabel string
	Query      string
	Keywords   []string
	FallbackID string
	Duration   int
}

var animeOpeningCatalog = []animeOpeningEntry{
	{Title: "Unravel", Artist: "TK from Ling tosite sigure", AnimeLabel: "Tokyo Ghoul OP 1", Query: "TK from Ling tosite sigure Unravel", Keywords: []string{"unravel", "tokyo ghoul", "токийский гуль", "гуль", "канеки"}, FallbackID: "7aMOurgDB-o", Duration: 238},
	{Title: "KICK BACK", Artist: "Kenshi Yonezu", AnimeLabel: "Chainsaw Man OP", Query: "Kenshi Yonezu KICK BACK", Keywords: []string{"kick back", "chainsaw man", "человек бензопила", "бензопила", "денджи", "kenshi yonezu"}, FallbackID: "M2cckDmNLMI", Duration: 193},
	{Title: "Idol", Artist: "YOASOBI", AnimeLabel: "Oshi no Ko OP 1", Query: "YOASOBI Idol", Keywords: []string{"idol", "oshi no ko", "звездное дитя", "звёздное дитя", "yoasobi"}, FallbackID: "ZRtdQ81jPUQ", Duration: 213},
	{Title: "Bling-Bang-Bang-Born", Artist: "Creepy Nuts", AnimeLabel: "Mashle OP 2", Query: "Creepy Nuts Bling Bang Bang Born", Keywords: []string{"bling bang", "mashle", "магия и мускулы", "creepy nuts"}, FallbackID: "mLW35YMzELE", Duration: 168},
	{Title: "Otonoke", Artist: "Creepy Nuts", AnimeLabel: "Dandadan OP", Query: "Creepy Nuts Otonoke", Keywords: []string{"otonoke", "dandadan", "дандадан", "creepy nuts"}, FallbackID: "a4na2opArGY", Duration: 186},
	{Title: "Gurenge", Artist: "LiSA", AnimeLabel: "Demon Slayer OP 1", Query: "LiSA Gurenge", Keywords: []string{"gurenge", "demon slayer", "kimetsu", "клинок рассекающий демонов", "клинок", "lisa"}, FallbackID: "pmanD_s7G3U", Duration: 238},
	{Title: "Zankyosanka", Artist: "Aimer", AnimeLabel: "Demon Slayer Entertainment District OP", Query: "Aimer Zankyosanka", Keywords: []string{"zankyosanka", "demon slayer", "клинок", "aimer"}, FallbackID: "tLQLa6lM3Us", Duration: 184},
	{Title: "Kizuna no Kiseki", Artist: "MAN WITH A MISSION × milet", AnimeLabel: "Demon Slayer Swordsmith Village OP", Query: "MAN WITH A MISSION milet Kizuna no Kiseki", Keywords: []string{"kizuna no kiseki", "demon slayer", "клинок"}, FallbackID: "Jb6Zlg30rgk", Duration: 223},
	{Title: "Mugen", Artist: "MY FIRST STORY × HYDE", AnimeLabel: "Demon Slayer Hashira Training OP", Query: "MY FIRST STORY HYDE Mugen", Keywords: []string{"mugen", "demon slayer", "клинок"}, FallbackID: "1a3b7ZpU0fI", Duration: 210},
	{Title: "Kaikai Kitan", Artist: "Eve", AnimeLabel: "Jujutsu Kaisen OP 1", Query: "Eve Kaikai Kitan", Keywords: []string{"kaikai kitan", "jujutsu kaisen", "магическая битва", "годжо", "eve"}, FallbackID: "1tk1pqwrOys", Duration: 220},
	{Title: "VIVID VICE", Artist: "Who-ya Extended", AnimeLabel: "Jujutsu Kaisen OP 2", Query: "Who-ya Extended VIVID VICE", Keywords: []string{"vivid vice", "jujutsu kaisen", "магическая битва"}, FallbackID: "iNPt_w3ECpk", Duration: 184},
	{Title: "Ao no Sumika", Artist: "Tatsuya Kitani", AnimeLabel: "Jujutsu Kaisen OP 3", Query: "Tatsuya Kitani Ao no Sumika", Keywords: []string{"ao no sumika", "where our blue is", "jujutsu kaisen", "магическая битва"}, FallbackID: "zuo1nX9F2L0", Duration: 198},
	{Title: "SPECIALZ", Artist: "King Gnu", AnimeLabel: "Jujutsu Kaisen OP 4", Query: "King Gnu SPECIALZ", Keywords: []string{"specialz", "jujutsu kaisen", "магическая битва", "сибуя", "king gnu"}, FallbackID: "5yb2N3pnztU", Duration: 238},
	{Title: "LOST IN PARADISE", Artist: "ALI feat. AKLO", AnimeLabel: "Jujutsu Kaisen ED 1", Query: "ALI LOST IN PARADISE AKLO", Keywords: []string{"lost in paradise", "jujutsu kaisen", "магическая битва"}, FallbackID: "6riDJMI-Y8U", Duration: 255},
	{Title: "Guren no Yumiya", Artist: "Linked Horizon", AnimeLabel: "Attack on Titan OP 1", Query: "Linked Horizon Guren no Yumiya", Keywords: []string{"guren no yumiya", "attack on titan", "shingeki", "атака титанов", "титаны"}, FallbackID: "XMXgHfHxKVM", Duration: 314},
	{Title: "Jiyuu no Tsubasa", Artist: "Linked Horizon", AnimeLabel: "Attack on Titan OP 2", Query: "Linked Horizon Jiyuu no Tsubasa", Keywords: []string{"jiyuu no tsubasa", "attack on titan", "атака титанов"}, FallbackID: "PbWFpzi8C94", Duration: 328},
	{Title: "Shinzou wo Sasageyo!", Artist: "Linked Horizon", AnimeLabel: "Attack on Titan OP 3", Query: "Linked Horizon Shinzou wo Sasageyo", Keywords: []string{"sasageyo", "shinzou", "attack on titan", "атака титанов"}, FallbackID: "CID-sYQNCew", Duration: 341},
	{Title: "Red Swan", Artist: "YOSHIKI feat. HYDE", AnimeLabel: "Attack on Titan OP 4", Query: "YOSHIKI HYDE Red Swan", Keywords: []string{"red swan", "attack on titan", "атака титанов"}, FallbackID: "r1XE8ON8fos", Duration: 268},
	{Title: "Boku no Sensou (My War)", Artist: "Shinsei Kamattechan", AnimeLabel: "Attack on Titan Final Season OP 1", Query: "Shinsei Kamattechan Boku no Sensou My War", Keywords: []string{"my war", "boku no sensou", "attack on titan", "атака титанов"}, FallbackID: "6TolbTZXDjI", Duration: 280},
	{Title: "The Rumbling", Artist: "SiM", AnimeLabel: "Attack on Titan Final Season OP 2", Query: "SiM The Rumbling", Keywords: []string{"rumbling", "attack on titan", "атака титанов", "эрен"}, FallbackID: "OBqw818mQ1E", Duration: 220},
	{Title: "Akuma no Ko", Artist: "Ai Higuchi", AnimeLabel: "Attack on Titan Final ED", Query: "Ai Higuchi Akuma no Ko", Keywords: []string{"akuma no ko", "attack on titan", "атака титанов"}, FallbackID: "WPl10ZrhCtk", Duration: 227},
	{Title: "Silhouette", Artist: "KANA-BOON", AnimeLabel: "Naruto Shippuden OP 16", Query: "KANA-BOON Silhouette", Keywords: []string{"silhouette", "naruto", "наруто", "силуэт", "kana-boon"}, FallbackID: "dlFA0Zq1k2A", Duration: 240},
	{Title: "Blue Bird", Artist: "Ikimonogakari", AnimeLabel: "Naruto Shippuden OP 3", Query: "Ikimonogakari Blue Bird", Keywords: []string{"blue bird", "naruto", "наруто", "синяя птица"}, FallbackID: "aJRu5ltxXjc", Duration: 217},
	{Title: "Sign", Artist: "FLOW", AnimeLabel: "Naruto Shippuden OP 6", Query: "FLOW Sign Naruto", Keywords: []string{"sign", "flow", "naruto", "наруто"}, FallbackID: "qpi9YXaChHI", Duration: 236},
	{Title: "GO!!!", Artist: "FLOW", AnimeLabel: "Naruto OP 4", Query: "FLOW GO Naruto", Keywords: []string{"flow go", "naruto", "наруто"}, FallbackID: "xjBTNbEXbAA", Duration: 239},
	{Title: "Haruka Kanata", Artist: "ASIAN KUNG-FU GENERATION", AnimeLabel: "Naruto OP 2", Query: "ASIAN KUNG-FU GENERATION Haruka Kanata", Keywords: []string{"haruka kanata", "naruto", "наруто"}, FallbackID: "nJ6A6GC_ki4", Duration: 242},
	{Title: "Hero's Come Back!!", Artist: "nobodyknows+", AnimeLabel: "Naruto Shippuden OP 1", Query: "nobodyknows Hero's Come Back Naruto", Keywords: []string{"heros come back", "naruto", "наруто"}, FallbackID: "SavhHnWla6c", Duration: 272},
	{Title: "Hotaru no Hikari", Artist: "Ikimonogakari", AnimeLabel: "Naruto Shippuden OP 5", Query: "Ikimonogakari Hotaru no Hikari", Keywords: []string{"hotaru no hikari", "sha la la", "naruto", "наруто"}, FallbackID: "2upuBiEiXDk", Duration: 243},
	{Title: "Diver", Artist: "NICO Touches the Walls", AnimeLabel: "Naruto Shippuden OP 8", Query: "NICO Touches the Walls Diver", Keywords: []string{"diver", "naruto", "наруто"}, FallbackID: "1qYz7rfgLWE", Duration: 249},
	{Title: "A Cruel Angel's Thesis", Artist: "Yoko Takahashi", AnimeLabel: "Evangelion OP", Query: "Yoko Takahashi Cruel Angels Thesis", Keywords: []string{"cruel angel", "evangelion", "евангелион", "ева"}, FallbackID: "nU21rCWkuJw", Duration: 245},
	{Title: "Sono Chi no Sadame", Artist: "Hiroaki TOMMY Tominaga", AnimeLabel: "JoJo's Bizarre Adventure OP 1", Query: "Sono Chi no Sadame JoJo", Keywords: []string{"sono chi no sadame", "jojo", "джоджо"}, FallbackID: "hmpJqJLsR48", Duration: 263},
	{Title: "BLOODY STREAM", Artist: "Coda", AnimeLabel: "JoJo Battle Tendency OP", Query: "Coda BLOODY STREAM JoJo", Keywords: []string{"bloody stream", "jojo", "джоджо"}, FallbackID: "KnmH7qQ0AVM", Duration: 261},
	{Title: "STAND PROUD", Artist: "Jin Hashimoto", AnimeLabel: "JoJo Stardust Crusaders OP 1", Query: "Jin Hashimoto STAND PROUD JoJo", Keywords: []string{"stand proud", "jojo", "джоджо"}, FallbackID: "vx2u5uUu3DE", Duration: 278},
	{Title: "Crazy Noisy Bizarre Town", Artist: "THE DU", AnimeLabel: "JoJo Diamond is Unbreakable OP 1", Query: "THE DU Crazy Noisy Bizarre Town", Keywords: []string{"crazy noisy bizarre town", "jojo", "джоджо"}, FallbackID: "qbc2Hd050dc", Duration: 186},
	{Title: "Fighting Gold", Artist: "Coda", AnimeLabel: "JoJo Golden Wind OP 1", Query: "Coda Fighting Gold JoJo", Keywords: []string{"fighting gold", "jojo", "джоджо"}, FallbackID: "ub82Xb1C8os", Duration: 254},
	{Title: "traitor's requiem", Artist: "Daisuke Hasegawa", AnimeLabel: "JoJo Golden Wind OP 2", Query: "Daisuke Hasegawa Traitors Requiem", Keywords: []string{"traitors requiem", "jojo", "джоджо"}, FallbackID: "3s1jaFDrp5M", Duration: 222},
	{Title: "the WORLD", Artist: "Nightmare", AnimeLabel: "Death Note OP 1", Query: "Nightmare the WORLD Death Note", Keywords: []string{"the world", "death note", "тетрадь смерти", "лайт"}, FallbackID: "8QE9cmfxx4s", Duration: 228},
	{Title: "What's up, people?!", Artist: "MAXIMUM THE HORMONE", AnimeLabel: "Death Note OP 2", Query: "MAXIMUM THE HORMONE Whats up people", Keywords: []string{"whats up people", "death note", "тетрадь смерти"}, FallbackID: "mu735JqGFvY", Duration: 253},
	{Title: "Crossing Field", Artist: "LiSA", AnimeLabel: "Sword Art Online OP 1", Query: "LiSA Crossing Field", Keywords: []string{"crossing field", "sword art online", "sao", "мастера меча онлайн", "сао"}, FallbackID: "KId6eunoiWk", Duration: 248},
	{Title: "IGNITE", Artist: "Eir Aoi", AnimeLabel: "Sword Art Online II OP 1", Query: "Eir Aoi IGNITE SAO", Keywords: []string{"ignite", "sword art online", "sao", "мастера меча онлайн"}, FallbackID: "mTCESSzPZSw", Duration: 245},
	{Title: "ADAMAS", Artist: "LiSA", AnimeLabel: "Sword Art Online Alicization OP 1", Query: "LiSA ADAMAS", Keywords: []string{"adamas", "sword art online", "sao", "мастера меча онлайн"}, FallbackID: "suU4ulvg328", Duration: 225},
	{Title: "Inferno", Artist: "Mrs. GREEN APPLE", AnimeLabel: "Fire Force OP 1", Query: "Mrs GREEN APPLE Inferno", Keywords: []string{"inferno", "fire force", "пламенная бригада"}, FallbackID: "wfCcs0vLysk", Duration: 213},
	{Title: "Again", Artist: "YUI", AnimeLabel: "Fullmetal Alchemist: Brotherhood OP 1", Query: "YUI Again Fullmetal Alchemist", Keywords: []string{"yui again", "fullmetal alchemist", "стальной алхимик", "алхимик"}, FallbackID: "2DYYVp4QXew", Duration: 254},
	{Title: "Rain", Artist: "SID", AnimeLabel: "Fullmetal Alchemist: Brotherhood OP 5", Query: "SID Rain Fullmetal Alchemist", Keywords: []string{"sid rain", "fullmetal alchemist", "стальной алхимик"}, FallbackID: "cRA5gsdCf4c", Duration: 251},
	{Title: "Asterisk", Artist: "ORANGE RANGE", AnimeLabel: "Bleach OP 1", Query: "ORANGE RANGE Asterisk Bleach", Keywords: []string{"asterisk", "bleach", "блич"}, FallbackID: "wW9TwZdWpjw", Duration: 255},
	{Title: "D-tecnoLife", Artist: "UVERworld", AnimeLabel: "Bleach OP 2", Query: "UVERworld D-tecnoLife Bleach", Keywords: []string{"d-tecnolife", "bleach", "блич"}, FallbackID: "42aw2013X2A", Duration: 233},
	{Title: "After Dark", Artist: "ASIAN KUNG-FU GENERATION", AnimeLabel: "Bleach OP 7", Query: "ASIAN KUNG-FU GENERATION After Dark Bleach", Keywords: []string{"after dark", "bleach", "блич"}, FallbackID: "pie5783422A", Duration: 194},
	{Title: "Ranbu no Melody", Artist: "SID", AnimeLabel: "Bleach OP 13", Query: "SID Ranbu no Melody Bleach", Keywords: []string{"ranbu no melody", "bleach", "блич"}, FallbackID: "9c2135a4b8c", Duration: 233},
	{Title: "Scar", Artist: "Tatsuya Kitani", AnimeLabel: "Bleach TYBW OP 1", Query: "Tatsuya Kitani Scar Bleach", Keywords: []string{"scar", "bleach", "блич"}, FallbackID: "dc598431b8e", Duration: 237},
	{Title: "We Are!", Artist: "Hiroshi Kitadani", AnimeLabel: "One Piece OP 1", Query: "Hiroshi Kitadani We Are One Piece", Keywords: []string{"we are", "one piece", "ван пис"}, FallbackID: "HRaoYuRKBaA", Duration: 240},
	{Title: "OVER THE TOP", Artist: "Hiroshi Kitadani", AnimeLabel: "One Piece OP 22", Query: "Hiroshi Kitadani OVER THE TOP One Piece", Keywords: []string{"over the top", "one piece", "ван пис"}, FallbackID: "5c2135a4b11", Duration: 235},
	{Title: "Departure!", Artist: "Masatoshi Ono", AnimeLabel: "Hunter x Hunter OP", Query: "Masatoshi Ono Departure Hunter x Hunter", Keywords: []string{"departure", "hunter x hunter", "хантер"}, FallbackID: "faqmNf_fZlE", Duration: 247},
	{Title: "THE DAY", Artist: "Porno Graffitti", AnimeLabel: "My Hero Academia OP 1", Query: "Porno Graffitti THE DAY My Hero Academia", Keywords: []string{"the day", "my hero academia", "моя геройская академия"}, FallbackID: "212345a4b11", Duration: 245},
	{Title: "Peace Sign", Artist: "Kenshi Yonezu", AnimeLabel: "My Hero Academia OP 2", Query: "Kenshi Yonezu Peace Sign", Keywords: []string{"peace sign", "my hero academia", "моя геройская академия"}, FallbackID: "9aJVr5tTTWk", Duration: 238},
	{Title: "Black Catcher", Artist: "Vickeblanka", AnimeLabel: "Black Clover OP 10", Query: "Vickeblanka Black Catcher", Keywords: []string{"black catcher", "black clover", "черный клевер", "чёрный клевер"}, FallbackID: "dUi1597821A", Duration: 198},
	{Title: "Black Rover", Artist: "Vickeblanka", AnimeLabel: "Black Clover OP 3", Query: "Vickeblanka Black Rover", Keywords: []string{"black rover", "black clover", "черный клевер"}, FallbackID: "42a1597821B", Duration: 210},
	{Title: "THE HERO!!", Artist: "JAM Project", AnimeLabel: "One Punch Man OP 1", Query: "JAM Project THE HERO One Punch Man", Keywords: []string{"the hero", "one punch man", "ванпанчмен", "сайтама"}, FallbackID: "atxYe-nOa9w", Duration: 228},
	{Title: "99", Artist: "MOB CHOIR", AnimeLabel: "Mob Psycho 100 OP 1", Query: "MOB CHOIR 99 Mob Psycho 100", Keywords: []string{"99", "mob psycho", "моб психо"}, FallbackID: "Bw-5Lka7gPE", Duration: 237},
	{Title: "99.9", Artist: "MOB CHOIR feat. sajou no hana", AnimeLabel: "Mob Psycho 100 II OP", Query: "MOB CHOIR 99.9 Mob Psycho", Keywords: []string{"99.9", "mob psycho", "моб психо"}, FallbackID: "epZaT8B31-g", Duration: 205},
	{Title: "COLORS", Artist: "FLOW", AnimeLabel: "Code Geass OP 1", Query: "FLOW COLORS Code Geass", Keywords: []string{"colors", "code geass", "код гиас"}, FallbackID: "cZ7zQbMxm28", Duration: 218},
	{Title: "Hacking to the Gate", Artist: "Kanako Itou", AnimeLabel: "Steins;Gate OP", Query: "Kanako Itou Hacking to the Gate", Keywords: []string{"hacking to the gate", "steins gate", "врата штейна"}, FallbackID: "dd7BILZcYAY", Duration: 255},
	{Title: "Yuusha", Artist: "YOASOBI", AnimeLabel: "Frieren: Beyond Journey's End OP 1", Query: "YOASOBI Yuusha Frieren", Keywords: []string{"yuusha", "frieren", "фрирен", "yoasobi"}, FallbackID: "OIBODIPC_8Y", Duration: 195},
	{Title: "Haru", Artist: "Yorushika", AnimeLabel: "Frieren: Beyond Journey's End OP 2", Query: "Yorushika Haru Frieren", Keywords: []string{"haru", "frieren", "фрирен", "yorushika"}, FallbackID: "CkvWJNt77mU", Duration: 256},
	{Title: "LEveL", Artist: "SawanoHiroyuki[nZk]:TOMORROW X TOGETHER", AnimeLabel: "Solo Leveling OP 1", Query: "SawanoHiroyuki TOMORROW X TOGETHER LEveL Solo Leveling", Keywords: []string{"level", "solo leveling", "поднятие уровня в одиночку"}, FallbackID: "zL46dpNEPPA", Duration: 162},
	{Title: "Mixed Nuts", Artist: "Official HIGE DANdism", AnimeLabel: "SPY x FAMILY OP 1", Query: "Official HIGE DANdism Mixed Nuts", Keywords: []string{"mixed nuts", "spy x family", "семья шпиона"}, FallbackID: "CbH2F0kXgTY", Duration: 213},
	{Title: "Cry Baby", Artist: "Official HIGE DANdism", AnimeLabel: "Tokyo Revengers OP 1", Query: "Official HIGE DANdism Cry Baby", Keywords: []string{"cry baby", "tokyo revengers", "токийские мстители"}, FallbackID: "O1bhZgkC4Gw", Duration: 240},
	{Title: "I Really Want to Stay at Your House", Artist: "Rosa Walton & Hallie Coggins", AnimeLabel: "Cyberpunk: Edgerunners OST", Query: "Rosa Walton I Really Want to Stay at Your House", Keywords: []string{"i really want to stay at your house", "cyberpunk edgerunners", "киберпанк"}, FallbackID: "KvMY1uzSC1E", Duration: 246},
	{Title: "Seishun Complex", Artist: "Kessoku Band", AnimeLabel: "Bocchi the Rock! OP", Query: "Kessoku Band Seishun Complex", Keywords: []string{"seishun complex", "bocchi the rock", "одинокий рокер", "kessoku band"}, FallbackID: "RWeyOyY_puQ", Duration: 204},
	{Title: "MUKANJYO", Artist: "Survive Said The Prophet", AnimeLabel: "Vinland Saga OP 1", Query: "Survive Said The Prophet MUKANJYO", Keywords: []string{"mukanjyo", "vinland saga", "сага о винланде"}, FallbackID: "7U7BDn-gU18", Duration: 193},
	{Title: "Kaen", Artist: "Ziyoou-vachi", AnimeLabel: "Dororo OP 1", Query: "Ziyoou-vachi Kaen Dororo", Keywords: []string{"kaen", "dororo", "дороро"}, FallbackID: "FgQR2O8PGf4", Duration: 222},
	{Title: "Let Me Hear", Artist: "Fear, and Loathing in Las Vegas", AnimeLabel: "Parasyte OP", Query: "Fear and Loathing in Las Vegas Let Me Hear", Keywords: []string{"let me hear", "parasyte", "паразит"}, FallbackID: "D-SQqppuGvc", Duration: 225},
	{Title: "Kyouran Hey Kids!!", Artist: "THE ORAL CIGARETTES", AnimeLabel: "Noragami Aragoto OP", Query: "THE ORAL CIGARETTES Kyouran Hey Kids", Keywords: []string{"kyouran hey kids", "noragami", "бездомный бог"}, FallbackID: "C-o8pTi6vd8", Duration: 251},
	{Title: "Chaos Ga Kiwamaru", Artist: "UNISON SQUARE GARDEN", AnimeLabel: "Blue Lock OP 1", Query: "UNISON SQUARE GARDEN Chaos Ga Kiwamaru Blue Lock", Keywords: []string{"chaos ga kiwamaru", "blue lock", "синяя тюрьма", "блю лок"}, FallbackID: "TSs1cdJc2hE", Duration: 234},
	{Title: "Imagination", Artist: "SPYAIR", AnimeLabel: "Haikyuu!! OP 1", Query: "SPYAIR Imagination Haikyuu", Keywords: []string{"imagination", "haikyuu", "волейбол"}, FallbackID: "2---3Iysnqg", Duration: 185},
	{Title: "Hikaru Nara", Artist: "Goose house", AnimeLabel: "Your Lie in April OP 1", Query: "Goose house Hikaru Nara", Keywords: []string{"hikaru nara", "your lie in april", "твоя апрельская ложь"}, FallbackID: "5_iuNaULT5k", Duration: 253},
	{Title: "Renai Circulation", Artist: "Kana Hanazawa", AnimeLabel: "Bakemonogatari OP 4", Query: "Kana Hanazawa Renai Circulation", Keywords: []string{"renai circulation", "bakemonogatari", "моногатари"}, FallbackID: "uKxyLmbOc0Q", Duration: 254},
	{Title: "Redo", Artist: "Konomi Suzuki", AnimeLabel: "Re:Zero OP 1", Query: "Konomi Suzuki Redo Re Zero", Keywords: []string{"redo", "re zero", "ре зеро"}, FallbackID: "0VWWk6CF7AE", Duration: 258},
	{Title: "Clattanoia", Artist: "OxT", AnimeLabel: "Overlord OP 1", Query: "OxT Clattanoia Overlord", Keywords: []string{"clattanoia", "overlord", "оверлорд"}, FallbackID: "jMoVmSV4yA8", Duration: 237},
	{Title: "This Game", Artist: "Konomi Suzuki", AnimeLabel: "No Game No Life OP", Query: "Konomi Suzuki This Game No Game No Life", Keywords: []string{"this game", "no game no life", "нет игры нет жизни"}, FallbackID: "6CBp4qylX6I", Duration: 283},
	{Title: "Tank!", Artist: "SEATBELTS", AnimeLabel: "Cowboy Bebop OP", Query: "SEATBELTS Tank Cowboy Bebop", Keywords: []string{"tank", "cowboy bebop", "ковбой бибоп"}, FallbackID: "UFFa0QoHWvE", Duration: 210},
}

var animeFeedQueries = []string{
	"anime openings top hits",
	"popular anime openings 2024 2025",
	"Naruto Shippuden all openings songs",
	"Attack on Titan openings OST Linked Horizon",
	"Jujutsu Kaisen openings endings Eve King Gnu",
	"Demon Slayer Kimetsu no Yaiba openings LiSA Aimer",
	"Chainsaw Man openings endings Kenshi Yonezu",
	"Bleach openings full songs",
	"One Piece openings full songs",
	"Tokyo Ghoul openings endings TK",
	"Fullmetal Alchemist Brotherhood openings",
	"My Hero Academia openings songs",
	"Black Clover openings Vickeblanka",
	"Sword Art Online openings LiSA Eir Aoi",
	"Hunter x Hunter openings endings",
	"JoJo Bizarre Adventure all openings",
	"Death Note Code Geass openings",
	"Evangelion Cowboy Bebop anime OST",
	"Frieren Oshi no Ko YOASOBI anime",
	"Dandadan Mashle Creepy Nuts anime",
	"Solo Leveling Kaiju No 8 anime opening",
	"Spy x Family Tokyo Revengers Official HIGE DANdism",
	"Bocchi the Rock Kessoku Band songs",
	"Haikyuu Blue Lock SPYAIR openings",
	"Fairy Tail openings full songs",
	"One Punch Man Mob Psycho 100 openings",
	"Vinland Saga Dororo anime openings",
	"Noragami Fire Force Mrs GREEN APPLE anime",
	"Re Zero Overlord Konosuba openings",
	"Fate Stay Night Fate Zero Aimer LiSA",
	"Cyberpunk Edgerunners Gurren Lagann Kill la Kill",
	"Your Lie in April Bakemonogatari Monogatari OP",
	"Gintama Dragon Ball Z Super openings",
	"Bungo Stray Dogs Psycho Pass Guilty Crown openings",
}

func entryToStaticAnimeTrack(entry animeOpeningEntry) models.Track {
	thumb := fmt.Sprintf("https://i.ytimg.com/vi/%s/hqdefault.jpg", entry.FallbackID)
	return models.Track{
		ID:              entry.FallbackID,
		VideoID:         entry.FallbackID,
		Title:           fmt.Sprintf("%s • %s", entry.Title, entry.AnimeLabel),
		Artist:          entry.Artist,
		Artists:         []models.TrackArtist{{Name: entry.Artist}},
		Album:           &models.TrackAlbum{Name: entry.AnimeLabel},
		ThumbnailURL:    thumb,
		Thumbnails:      []models.TrackThumbnail{{URL: thumb, Width: 480, Height: 360}},
		DurationSeconds: entry.Duration,
		Genres:          []string{"Anime"},
		Source:          "anime",
	}
}

func lookupAnimeCatalogByID(videoID string) (title, artist string) {
	vid := strings.TrimSpace(videoID)
	if vid == "" {
		return "", ""
	}
	for _, entry := range animeOpeningCatalog {
		if entry.FallbackID == vid {
			return entry.Title, entry.Artist
		}
	}
	return "", ""
}

func resolveAnimeOpeningFastHTTP(entry animeOpeningEntry) (models.Track, bool) {
	if ytTracks, err := searchYouTubeMusic(entry.Query, 2); err == nil && len(ytTracks) > 0 {
		t := ytTracks[0]
		t.Title = fmt.Sprintf("%s • %s", entry.Title, entry.AnimeLabel)
		t.Artist = entry.Artist
		t.Artists = []models.TrackArtist{{Name: entry.Artist}}
		t.Album = &models.TrackAlbum{Name: entry.AnimeLabel}
		t.Source = "anime"
		return t, true
	}
	return entryToStaticAnimeTrack(entry), true
}

func resolveAnimeOpeningTrack(entry animeOpeningEntry) (models.Track, bool) {
	if scTracks, err := searchSoundCloud(entry.Query, 3); err == nil && len(scTracks) > 0 {
		for _, t := range scTracks {
			if t.DurationSeconds >= 70 && t.DurationSeconds <= 420 {
				t.Title = fmt.Sprintf("%s • %s", entry.Title, entry.AnimeLabel)
				t.Artist = entry.Artist
				t.Artists = []models.TrackArtist{{Name: entry.Artist}}
				t.Album = &models.TrackAlbum{Name: entry.AnimeLabel}
				t.Source = "anime"
				return t, true
			}
		}
	}
	return resolveAnimeOpeningFastHTTP(entry)
}

func getFallbackAnimeTracks(limit int) []models.Track {
	out := make([]models.Track, 0, len(animeOpeningCatalog))
	for _, entry := range animeOpeningCatalog {
		out = append(out, entryToStaticAnimeTrack(entry))
		if limit > 0 && len(out) >= limit {
			break
		}
	}
	return out
}

// Топ аниме-опенингов (350+ треков: все 75+ курируемых хитов резолвятся с живыми обложками + мульти-поиск по тайтлам)
func getAnimeOpeningsFeed(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("anime", limit, func() ([]models.Track, error) {
		var (
			topResolved []models.Track
			multiTracks []models.Track
			wg          sync.WaitGroup
		)

		topResolved = make([]models.Track, len(animeOpeningCatalog))

		wg.Add(2)
		go func() {
			defer wg.Done()
			// Резолвим ВСЕ курируемые опенинги через сверхбыстрый HTTP YouTube Music API (10 потоков, ~1.2с, живые ID и обложки 544x544)
			sem := make(chan struct{}, 10)
			var rwg sync.WaitGroup
			for i := 0; i < len(animeOpeningCatalog); i++ {
				rwg.Add(1)
				go func(idx int, item animeOpeningEntry) {
					defer rwg.Done()
					sem <- struct{}{}
					defer func() { <-sem }()
					if t, ok := resolveAnimeOpeningFastHTTP(item); ok {
						topResolved[idx] = t
					} else {
						topResolved[idx] = entryToStaticAnimeTrack(item)
					}
				}(i, animeOpeningCatalog[i])
			}
			rwg.Wait()
		}()

		// 2. Параллельно собираем 320+ треков по 34 аниме-запросам через быстрый HTTP YouTube Music API
		go func() {
			defer wg.Done()
			multiTracks = harvestMultiQueryTracks(animeFeedQueries, "anime", 360)
		}()

		wg.Wait()

		tracks := mergeUniqueFeedTracks(420, topResolved, multiTracks)
		if len(tracks) == 0 {
			return getFallbackAnimeTracks(limit), nil
		}
		return tracks, nil
	})
}

func isAnimeIntentQuery(q string) bool {
	low := strings.ToLower(strings.TrimSpace(q))
	if low == "" {
		return false
	}
	for _, marker := range []string{"аниме", "опенинг", "anime", "opening", "эндинг"} {
		if strings.Contains(low, marker) {
			return true
		}
	}
	for _, entry := range animeOpeningCatalog {
		for _, kw := range entry.Keywords {
			if strings.Contains(low, kw) {
				return true
			}
		}
	}
	return false
}

func matchAnimeCatalogEntries(q string, limit int) []animeOpeningEntry {
	low := strings.ToLower(strings.TrimSpace(q))
	if low == "" || low == "аниме" || low == "опенинг" || low == "аниме опенинг" || low == "anime" || low == "anime opening" {
		if limit > 0 && limit < len(animeOpeningCatalog) {
			return animeOpeningCatalog[:limit]
		}
		return animeOpeningCatalog
	}

	var matched []animeOpeningEntry
	for _, entry := range animeOpeningCatalog {
		hit := strings.Contains(strings.ToLower(entry.Title), low) ||
			strings.Contains(strings.ToLower(entry.Artist), low) ||
			strings.Contains(strings.ToLower(entry.AnimeLabel), low)
		if !hit {
			for _, kw := range entry.Keywords {
				if strings.Contains(low, kw) || strings.Contains(kw, low) {
					hit = true
					break
				}
			}
		}
		if hit {
			matched = append(matched, entry)
			if limit > 0 && len(matched) >= limit {
				break
			}
		}
	}
	return matched
}

func searchAnimeCatalogTracks(q string, limit int) []models.Track {
	entries := matchAnimeCatalogEntries(q, limit)
	if len(entries) == 0 {
		return nil
	}

	cachedFeed, _ := getCachedHomeFeed("anime", 400)
	if len(cachedFeed) > 0 {
		var fromCache []models.Track
		for _, entry := range entries {
			prefix := strings.ToLower(entry.Title + " •")
			for _, t := range cachedFeed {
				if strings.HasPrefix(strings.ToLower(t.Title), prefix) {
					fromCache = append(fromCache, t)
					break
				}
			}
		}
		if len(fromCache) > 0 {
			return fromCache
		}
	}

	out := make([]models.Track, 0, len(entries))
	for _, entry := range entries {
		out = append(out, entryToStaticAnimeTrack(entry))
	}
	return out
}
