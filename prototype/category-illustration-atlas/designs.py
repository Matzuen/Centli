"""Original Centli category illustrations. Coordinates use a 96 × 96 grid."""

PALETTES = {
    'food': ('#FFF1DE', '#F6C568', '#DF7953', '#703D35'),
    'travel': ('#E8F3FF', '#9CC8F5', '#537FC4', '#273D68'),
    'home': ('#EEE9FF', '#C5B2F4', '#8D6AC4', '#503A74'),
    'life': ('#FFEAF0', '#F3AFCA', '#D86793', '#71364D'),
    'care': ('#E4F6EC', '#A9DBC6', '#57A490', '#2D5F54'),
    'money': ('#FFF2CB', '#F3CC65', '#C7883D', '#614525'),
    'electronics': ('#E9F1FF', '#ADC7EF', '#6688C5', '#30466F'),
    'office': ('#F1F0E9', '#D3CFBD', '#8B9A8A', '#4E594F'),
}


def shape(d, color='a'):
    return f'<path d="{d}" fill="{color}" stroke="i"/>'


def line(d, color='i'):
    return f'<path d="{d}" fill="none" stroke="{color}"/>'


def rect(x,y,w,h,r,color='a'):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{color}" stroke="i"/>'


def dot(x,y,r,color='w'):
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{color}" stroke="i"/>'


def art(*pieces):
    return ''.join(pieces)


SECTIONS = [
    ('food', '餐饮与食材', 'FOOD & DRINK', [
        ('dining', '餐饮', 1, art(shape('M21 46H75C73 61 63 71 48 71S23 61 21 46Z'),shape('M35 69H61V75H35Z','b'),line('M33 41C26 31 39 29 34 20M49 40C42 30 54 27 49 19M64 41C57 32 69 29 64 22'))),
        ('breakfast', '早餐', 0, art(shape('M23 43C13 36 20 24 30 23C37 14 59 14 66 23C77 24 83 36 73 43V72Q73 77 68 77H28Q23 77 23 72Z','b'),shape('M30 42C23 35 28 30 35 30C42 23 54 23 61 30C68 30 73 35 66 42V69H30Z'),dot(48,49,10,'w'))),
        ('takeout', '外卖', 0, art(shape('M19 34H77L69 74H27Z'),shape('M19 34L31 24H65L77 34L62 49H34Z','w'),line('M38 23V18H58V23'),line('M36 58H60M40 65H56'))),
        ('coffee', '咖啡', 0, art(shape('M64 39H73C85 39 81 58 67 60L63 53C75 53 76 46 71 46H64Z','w'),shape('M22 37H67L62 63Q61 72 46 72Q31 72 27 63Z'),line('M18 77H73M43 29C34 22 50 19 43 12M54 28C47 21 61 19 56 13'),shape('M40 50C45 45 55 44 55 52C55 59 43 60 40 55Z','b'))),
        ('tea', '茶饮', 0, art(shape('M51 37L58 14H68V20H63L58 37Z','w'),shape('M27 37H69L62 76H34Z'),rect(24,33,48,8,4,'w'),dot(40,65,3,'b'),dot(50,67,3,'b'),dot(58,61,3,'b'))),
        ('dessert', '甜点', 0, art(shape('M26 52H70L64 76H32Z'),shape('M23 52C22 44 27 40 33 40C31 31 43 30 45 22C55 25 62 31 61 38C69 39 74 45 73 52Z','w'),dot(50,19,5,'b'),line('M39 60L41 69M49 60V69M59 60L57 69'))),
        ('fruit', '水果', 0, art(shape('M48 34C27 19 17 43 27 64C32 77 42 78 48 72C57 79 66 74 71 62C79 40 68 23 48 34Z','b'),line('M48 34Q47 25 41 20'),shape('M49 30Q49 17 66 17Q64 30 49 30Z','w'))),
        ('groceries', '买菜', 0, art(shape('M51 40L65 22L73 26L66 42Z','w'),shape('M31 40Q17 35 24 23Q34 21 40 37Z','a'),shape('M44 39Q37 25 44 20Q57 21 56 39Z','b'),shape('M19 42H77L68 74H28Z','a'),line('M36 51L40 65M48 51V65M60 51L56 65'))),
    ]),
    ('travel', '交通与出行', 'GETTING AROUND', [
        ('transport', '交通', 1, art(shape('M19 46L28 30H65L77 47V65H19Z'),shape('M30 45L36 35H59L67 45Z','w'),dot(32,66,7,'b'),dot(64,66,7,'b'),line('M23 52H30M66 52H73'))),
        ('subway', '地铁', 0, art(rect(25,20,46,52,13),rect(32,28,32,21,6,'w'),dot(37,59,3,'b'),dot(59,59,3,'b'),line('M36 72L30 80M60 72L66 80M35 76H61'))),
        ('bus', '公交', 0, art(rect(20,24,56,46,10),rect(26,33,44,17,4,'w'),rect(27,66,10,10,3,'b'),rect(59,66,10,10,3,'b'),line('M31 59H35M61 59H65M47 34V49'))),
        ('taxi', '打车', 0, art(rect(40,22,16,9,3,'b'),shape('M20 47L29 31H66L76 47V65H20Z'),shape('M32 44L37 36H58L64 44Z','w'),dot(32,66,6,'b'),dot(64,66,6,'b'),line('M39 53H57'))),
        ('bike', '骑行', 0, art(dot(28,61,14,'w'),dot(68,61,14,'w'),shape('M28 61L41 39L55 61Z'),line('M35 37H46M55 61L65 38L70 61M65 38L61 29H72'))),
        ('fuel', '加油', 0, art(rect(22,23,36,50,6),rect(28,29,23,16,4,'w'),line('M17 75H63M58 61Q69 74 74 64V42L67 32'),shape('M69 37L73 31L80 38L76 46Z','b'))),
        ('flight', '机票', 0, art(shape('M45 41L45 23Q48 11 53 23V41L77 53V61L53 54V68L62 75V80L49 76L36 80V75L45 68V54L20 61V53Z'),line('M45 31H53'))),
        ('luggage', '旅行', 0, art(shape('M38 27V20Q38 17 41 17H55Q58 17 58 20V27H52V22H44V27Z','w'),rect(25,27,46,44,9),rect(31,69,9,7,3,'b'),rect(56,69,9,7,3,'b'),line('M38 34V64M58 34V64'),shape('M47 40L57 39L59 47L49 49Z','w'))),
    ]),
    ('home', '日用与居住', 'HOME & DAILY', [
        ('shopping', '日用', 1, art(shape('M25 34H71L76 75H20Z'),line('M36 44V32A12 12 0 0 1 60 32V44'),shape('M42 58L47 63L56 53Z','w'))),
        ('housing', '居住', 1, art(shape('M26 42L48 24L70 42V73H26Z'),shape('M19 44L48 19L77 44L71 50L48 30L25 50Z','b'),rect(42,52,13,21,4,'w'),dot(57,43,4,'w'))),
        ('rent', '房租', 0, art(dot(37,39,16),dot(37,39,6,'w'),shape('M48 48L72 72L67 77L60 70L55 74L50 69L54 65L43 54Z','b'))),
        ('utilities', '水电', 0, art(shape('M45 18C52 31 68 48 68 61C68 71 59 78 48 78C35 78 26 71 26 60C26 47 39 32 45 18Z'),shape('M49 39L37 56H46L43 69L58 51H49Z','w'))),
        ('clothes', '衣物', 0, art(shape('M35 23L22 29L15 44L28 52L34 45V75H62V45L68 52L81 44L74 29L61 23Q48 38 35 23Z'),line('M37 25Q48 45 59 25M37 66H59'))),
        ('furniture', '家具', 0, art(rect(29,25,38,32,10),shape('M22 48Q18 44 19 55L24 69H72L77 55Q78 44 71 48L65 57H31Z','b'),line('M30 69V76M66 69V76'),line('M48 33V47'))),
        ('repair', '维修', 0, art(shape('M57 19A17 17 0 0 0 40 42L21 61A9 9 0 0 0 34 74L54 54A17 17 0 0 0 77 36L66 43L55 34L61 20Z'),dot(29,66,3,'w'))),
        ('parcel', '快递', 0, art(shape('M20 33L48 21L76 33V65L48 77L20 65Z'),shape('M20 33L48 45L76 33L48 21Z','w'),shape('M38 26L65 38V52L56 56V42L29 30Z','b'),line('M48 45V77M26 55L39 61'))),
    ]),
    ('life', '娱乐与兴趣', 'PLAY & HOBBIES', [
        ('entertainment', '娱乐', 1, art(shape('M32 31H64C74 31 78 45 81 59C83 73 72 75 65 66L59 60H37L31 66C24 75 13 73 15 59C18 45 22 31 32 31Z'),line('M25 47H43M34 38V56'),dot(60,43,3,'w'),dot(68,51,3,'b'))),
        ('film', '电影', 0, art(rect(22,34,52,38,8),shape('M22 34L19 24L69 16L72 26Z','b'),line('M33 23L39 31M48 21L54 29M62 18L68 27'),shape('M43 45V62L57 53Z','w'))),
        ('music', '音乐', 0, art(shape('M44 29L70 21V59H62V35L51 38V66H44Z'),dot(39,65,10,'b'),dot(59,58,9,'b'),line('M22 33L18 27M25 26V20M20 41L14 40'))),
        ('sports', '运动', 0, art(dot(48,48,27,'a'),shape('M48 35L60 44L55 58H41L36 44Z','w'),line('M48 35V22M60 44L73 39M55 58L64 68M41 58L32 68M36 44L23 39'))),
        ('outdoors', '户外', 0, art(shape('M18 70L48 27L79 70Z'),shape('M35 70L48 49L61 70Z','w'),line('M48 27V49M14 70H83'),dot(72,27,7,'b'))),
        ('pet', '宠物', 0, art(shape('M28 64C26 56 34 51 39 45C45 39 51 39 57 45C64 53 71 57 68 66C65 74 55 70 48 69C40 69 31 75 28 64Z'),dot(23,43,6,'b'),dot(37,32,7,'w'),dot(58,32,7,'w'),dot(73,43,6,'b'))),
        ('subscription', '订阅', 0, art(rect(22,25,52,49,9),line('M22 39H74M34 20V32M62 20V32'),shape('M42 48L59 57L42 65Z','w'))),
        ('camera', '摄影', 0, art(shape('M19 34H33L39 25H57L63 34H77V69H19Z'),dot(48,51,14,'w'),dot(48,51,7,'b'),dot(68,42,3,'w'))),
    ]),
    ('care', '医疗与学习', 'CARE & LEARNING', [
        ('medical', '医疗', 1, art(shape('M36 33V24Q36 21 40 21H56Q60 21 60 24V33H54V27H42V33Z','w'),rect(21,32,54,42,9),shape('M43 41H53V49H61V58H53V66H43V58H35V49H43Z','w'))),
        ('medicine', '药品', 0, art(rect(30,31,36,44,9),rect(28,22,40,13,4,'b'),rect(36,44,24,19,4,'w'),line('M43 54H53M48 49V59'))),
        ('dental', '牙科', 0, art(shape('M32 24C40 22 42 27 48 27S56 22 64 24C78 26 76 42 70 53C67 59 68 73 61 75C53 77 55 58 48 58S43 77 35 75C28 73 29 59 26 53C20 42 18 26 32 24Z','w'),line('M35 34Q48 40 61 34'),dot(63,44,3,'b'))),
        ('education', '教育', 1, art(shape('M48 33Q34 23 18 28V66Q35 62 48 73Q61 62 78 66V28Q62 23 48 33Z','w'),line('M48 33V72M25 39Q34 37 41 42M25 48Q34 46 41 51M55 42Q62 37 71 39M55 51Q62 46 71 48'))),
        ('tuition', '学费', 0, art(shape('M15 40L48 25L81 40L48 54Z'),shape('M29 47V61Q48 74 67 61V47L48 54Z','b'),line('M76 43V62'),dot(76,66,4,'w'))),
        ('stationery', '文具', 0, art(rect(24,26,36,47,5,'w'),line('M30 37H52M30 45H48M30 53H42'),shape('M45 63L68 30L77 36L53 69L43 72Z'),line('M64 36L72 42'))),
        ('fitness', '健身', 0, art(rect(32,43,32,10,4,'b'),rect(19,29,15,39,5),rect(62,29,15,39,5),rect(14,38,6,21,3,'w'),rect(76,38,6,21,3,'w'))),
        ('personal-care', '护理', 0, art(shape('M35 36H56L65 45V73H27V45Z'),rect(38,28,16,11,3,'w'),shape('M44 28V20H62V25H50V28Z','b'),shape('M46 47C58 57 55 64 46 64C37 64 34 57 46 47Z','w'))),
    ]),
    ('money', '收入与资金', 'MONEY & TRANSFERS', [
        ('salary', '工资', 1, art(rect(20,31,56,37,7),rect(25,37,46,25,5,'w'),dot(48,49,7,'b'),line('M28 25H69M34 19H64'))),
        ('red-packet', '红包', 1, art(rect(29,20,38,56,8,'b'),shape('M29 25Q48 47 67 25V39Q48 56 29 39Z'),dot(48,42,6,'w'),line('M38 66H58'))),
        ('investment', '理财', 1, art(rect(22,23,52,51,9,'w'),shape('M29 61H37V68H29ZM42 53H50V68H42ZM55 42H63V68H55Z'),line('M29 49L40 40L48 43L64 30M56 30H64V38'))),
        ('transfer', '转账', 1, art(shape('M18 36H60V27L77 42L60 57V48H18Z'),shape('M78 59H36V50L19 65L36 80V71H78Z','w'))),
        ('refund', '退款', 0, art(shape('M25 21H70V73L62 68L55 73L48 68L41 73L34 68L25 73Z','w'),shape('M61 51H46V59L33 47L46 35V43H61Z'),line('M34 28H61'))),
        ('bonus', '奖金', 0, art(shape('M33 56L30 78L42 71L47 78L51 58Z','b'),shape('M46 58L52 78L59 71L69 76L64 55Z','b'),dot(48,40,21),shape('M48 27L52 35L61 36L54 43L56 52L48 48L40 52L42 43L35 36L44 35Z','w'))),
        ('other-expense', '其他支出', 1, art(rect(21,27,54,47,9),shape('M33 49H51V41L64 52L51 63V55H33Z','w'),line('M27 34H68'))),
        ('other-income', '其他收入', 1, art(rect(21,27,54,47,9),shape('M35 49H45V40H51V49H61V55H51V64H45V55H35Z','w'),line('M27 34H68'))),
    ]),
]

# Additional purpose-built concepts that fill out the smaller Centli groups.
EXTENSIONS = [
    ('transport', 'transport', '停车', 'parking', art(
        shape('M28 22H54Q70 22 70 40Q70 58 54 58H40V77H28Z'),
        shape('M40 33V47H53Q59 47 59 40Q59 33 53 33Z', 'w'),
    )),
    ('transport', 'transport', '红绿灯', 'traffic-light', art(
        rect(32, 18, 32, 57, 9), dot(48, 31, 7, 'w'), dot(48, 47, 7, 'b'),
        dot(48, 63, 7, 'w'), line('M48 75V82M38 82H58'),
    )),
    ('transport', 'transport', '交通票', 'transit-pass', art(
        rect(22, 27, 52, 43, 8), line('M22 39H74M34 34V34.1M62 34V34.1'),
        dot(39, 55, 8, 'w'), line('M52 50H65M52 57H63'),
    )),
    ('transport', 'transport', '收费站', 'toll-gate', art(
        rect(21, 37, 21, 36, 5), rect(47, 37, 28, 7, 3, 'b'),
        line('M43 41L73 28M30 47V61M35 47V61M53 55H69M53 64H69'),
    )),
    ('electronics', 'electronics', '无人机', 'drone', art(
        line('M37 42L26 32M59 42L70 32M37 56L26 67M59 56L70 67'),
        dot(23, 29, 8, 'w'), dot(73, 29, 8, 'w'), dot(23, 71, 8, 'w'), dot(73, 71, 8, 'w'),
        rect(35, 38, 26, 24, 7), dot(48, 48, 5, 'b'),
    )),
    ('electronics', 'electronics', '投影仪', 'projector', art(
        shape('M24 38H65Q72 38 72 46V67H24Z'), dot(38, 52, 8, 'w'),
        line('M72 45L80 38V64L72 58M35 68V74M61 68V74'),
    )),
    ('electronics', 'electronics', '游戏机', 'handheld-console', art(
        rect(20, 28, 56, 41, 12), line('M30 42H46M38 34V50'),
        dot(59, 40, 3, 'w'), dot(67, 49, 3, 'b'), dot(59, 57, 3, 'b'),
    )),
    ('electronics', 'electronics', '智能音箱', 'smart-speaker', art(
        shape('M32 32Q32 24 40 24H56Q64 24 64 32V67Q64 76 48 76Q32 76 32 67Z'),
        dot(48, 57, 10, 'w'), line('M42 36H54M44 44H52'),
    )),
    ('electronics', 'electronics', '麦克风', 'microphone', art(
        rect(39, 20, 18, 42, 9, 'w'), line('M29 45V49A19 19 0 0 0 67 49V45'),
        line('M48 68V78M37 79H59'),
    )),
    ('electronics', 'electronics', '移动电源', 'power-bank', art(
        rect(31, 27, 36, 49, 8), rect(42, 21, 14, 6, 2, 'b'),
        shape('M50 37L41 52H48L45 66L57 49H50Z', 'w'),
    )),
    ('electronics', 'electronics', '扫地机器人', 'robot-vacuum', art(
        shape('M48 23A26 26 0 1 0 48 75A26 26 0 1 0 48 23Z'),
        dot(48, 43, 5, 'w'), line('M30 59H38M58 59H66M43 68H53'),
    )),
    ('electronics', 'electronics', '条码扫描器', 'barcode-scanner', art(
        shape('M25 29H71L62 55H42Z', 'w'),
        shape('M43 52H58L68 76H53Z', 'b'),
        line('M33 37H65M36 43H62M39 49H59'),
    )),
    ('electronics', 'electronics', '智能家居', 'smart-home', art(
        shape('M18 46L48 20L78 46L72 53L48 32L24 53Z', 'b'),
        rect(27, 47, 42, 29, 8), dot(48, 57, 9, 'w'),
        line('M48 53V61M44 57H52'),
    )),
    ('electronics', 'electronics', '路由器', 'router', art(
        line('M36 49L29 24M60 49L67 24'), rect(20, 47, 56, 25, 8),
        dot(34, 60, 3, 'w'), dot(48, 60, 3, 'b'), dot(62, 60, 3, 'w'),
        line('M37 37Q48 26 59 37M41 42Q48 36 55 42'),
    )),
    ('electronics', 'electronics', '显示器支架', 'monitor-stand', art(
        rect(21, 22, 54, 37, 5), line('M48 59V70M38 76H58'),
        shape('M36 70H60L64 76H32Z', 'b'), dot(48, 40, 4, 'w'),
    )),
    ('life', 'care', '听诊器', 'stethoscope', art(
        line('M30 22V43Q30 54 42 54Q54 54 54 43V22'),
        line('M30 35Q27 68 49 68Q61 68 61 58V51'), dot(62, 47, 6, 'w'),
        dot(30, 21, 4, 'b'), dot(54, 21, 4, 'b'),
    )),
    ('life', 'care', '体温计', 'thermometer', art(
        shape('M43 50V27A9 9 0 0 1 61 27V50A16 16 0 1 1 43 50Z'),
        dot(52, 64, 7, 'w'), line('M52 37V59M61 34H67M61 43H66'),
    )),
    ('life', 'care', '急救箱', 'first-aid-kit', art(
        rect(23, 34, 50, 39, 8), rect(38, 24, 20, 11, 3, 'w'),
        shape('M43 42H53V50H61V59H53V67H43V59H35V50H43Z', 'w'),
    )),
    ('life', 'care', '医生', 'doctor', art(
        dot(48, 31, 12, 'w'), shape('M31 73V60Q31 49 42 49H54Q65 49 65 60V73Z'),
        shape('M38 49L48 62L58 49M48 62V74', 'w'),
        line('M45 29H51M48 26V32'),
    )),
    ('life', 'care', '眼科', 'eye-care', art(
        shape('M16 48Q48 17 80 48Q48 79 16 48Z', 'w'),
        dot(48, 48, 13, 'b'), dot(48, 48, 5, 'w'),
        line('M30 74L40 66M66 74L56 66'),
    )),
    ('life', 'care', '口腔护理', 'oral-care', art(
        shape('M31 22Q39 20 48 27Q57 20 65 22Q77 25 72 44L62 72Q58 80 54 69L49 55H45L40 69Q36 80 32 72L22 44Q17 25 31 22Z', 'w'),
        line('M43 33H53M48 31V37'),
    )),
    ('life', 'care', '疫苗', 'vaccine', art(
        shape('M32 31L58 57M26 37L52 63M45 22L71 48M57 23L66 14M23 57L14 66'),
        rect(43, 32, 13, 40, 4, 'w'), line('M40 40H59M40 57H59'),
    )),
    ('life', 'care', '医保卡', 'health-card', art(
        rect(19, 28, 58, 42, 8), dot(32, 45, 7, 'w'),
        line('M25 60H39M48 43H67M48 53H65M57 37V59'),
    )),
    ('life', 'care', '牙刷', 'toothbrush', art(
        line('M25 23L59 59Q66 67 73 58'), rect(19, 18, 14, 9, 3, 'w'),
        line('M23 29L18 33M27 26L23 31M31 23L28 28'),
    )),
    ('life', 'care', '康复', 'rehabilitation', art(
        dot(48, 22, 7, 'w'), line('M48 30V49L35 57L27 75M48 49L64 55L74 69'),
        line('M48 38L35 45L27 40M45 50L55 74'),
    )),
    ('life', 'care', '救护车', 'ambulance', art(
        shape('M18 42H57V68H18Z'), shape('M57 49H67L78 60V68H57Z', 'w'),
        rect(63, 52, 10, 9, 2), dot(32, 69, 6, 'b'), dot(66, 69, 6, 'b'),
        shape('M34 47H41V53H47V59H41V65H34V59H28V53H34Z', 'w'),
    )),
    ('life', 'care', '心电图', 'heart-monitor', art(
        rect(19, 29, 58, 42, 8), line('M25 51H36L41 41L48 61L55 46L60 51H71'),
        line('M38 24H58'),
    )),
    ('life', 'care', '处方', 'prescription', art(
        shape('M29 18H56L69 31V77H29Z', 'w'),
        line('M56 18V32H69M38 46H60M38 55H58M38 64H51'),
        shape('M51 40L57 43L54 50L48 47Z', 'b'),
    )),
    ('life', 'care', '血压计', 'blood-pressure', art(
        rect(23, 23, 50, 45, 9, 'w'), dot(48, 45, 13, 'w'),
        line('M48 45L54 38M34 70H62M35 31H43'),
        shape('M52 66L59 76H70V72H61L57 66Z', 'b'),
    )),
    ('life', 'care', '病历', 'medical-record', art(
        shape('M30 20H58L69 31V75H30Z', 'w'), line('M58 20V32H69'),
        shape('M44 40H52V47H59V55H52V62H44V55H37V47H44Z', 'b'),
        line('M38 69H61'),
    )),
    ('life', 'care', '护理', 'nursing', art(
        shape('M25 28Q25 20 33 20H63Q71 20 71 28V72H25Z'),
        shape('M44 34H52V42H60V50H52V58H44V50H36V42H44Z', 'w'),
        line('M35 64H61'),
    )),
    ('life', 'care', '体检', 'checkup', art(
        rect(25, 21, 46, 57, 9, 'w'), line('M35 34H61M35 64H61'),
        shape('M48 43V57M41 50H55Z', 'b'), dot(35, 66, 3, 'b'),
    )),
    ('office', 'office', '文件', 'document', art(
        shape('M29 18H55L69 32V75H29Z', 'w'),
        line('M55 18V33H69M38 45H60M38 54H60M38 63H55'),
    )),
    ('office', 'office', '订书机', 'stapler', art(
        shape('M23 52L29 35Q32 26 42 26H68L75 44H40L34 57Z', 'b'),
        line('M34 58H71M45 46V50'),
    )),
    ('office', 'office', '文件整理', 'file-tray', art(
        shape('M22 40H74L68 71H28Z'), rect(31, 27, 34, 11, 3, 'w'),
        line('M32 55H64M36 62H60'),
    )),
    ('office', 'office', '名片', 'business-card', art(
        rect(19, 29, 58, 39, 7, 'w'), dot(34, 45, 8, 'b'),
        line('M48 40H67M48 49H68M27 60H68'),
    )),
]
