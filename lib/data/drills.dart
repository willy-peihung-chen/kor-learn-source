import 'content_models.dart';

/// 句型替換練習。每組固定一個句型，每一步改一兩個地方，[DrillStep.change] 要寫清楚改了什麼。
///
/// tool/validate_content.py 會檢查：句尾是敬語、助詞與收尾音、常見拼寫錯誤、簡體字、
/// 中文題目不含韓文、步驟不重複、文法點 id 存在。
/// 沒有自動檢查、靠撰寫與審查時注意的：只用單字庫裡的字、文法只用
/// [PatternDrill.requiredPointIds] 列出的文法點。
/// 內容由 AI 撰寫，狀態一律「待查核」。
const List<PatternDrill> patternDrills = <PatternDrill>[
  PatternDrill(
    id: 'be_noun',
    title: '我是…／不是…',
    frame: '___은／는 ___이에요／예요.',
    requiredPointIds: <String>['eun_neun', 'ieyo', 'anieyo'],
    steps: <DrillStep>[
      DrillStep('基本句', '我是學生。', '저는 학생이에요.'),
      DrillStep('換名詞（沒有收尾音 → 예요）', '我是醫生。', '저는 의사예요.'),
      DrillStep('換主題', '朋友是醫生。', '친구는 의사예요.'),
      DrillStep('改成否定（沒有收尾音 → 가 아니에요）', '朋友不是醫生。', '친구는 의사가 아니에요.'),
      DrillStep('改回肯定、改成問句', '朋友是醫生嗎？', '친구는 의사예요?'),
    ],
  ),
  PatternDrill(
    id: 'go_place',
    title: '去哪裡',
    frame: '___에 가요.',
    requiredPointIds: <String>['e', 'ayo_eoyo', 'an'],
    steps: <DrillStep>[
      DrillStep('基本句', '去學校。', '학교에 가요.'),
      DrillStep('換地點', '去公司。', '회사에 가요.'),
      DrillStep('加時間', '明天去公司。', '내일 회사에 가요.'),
      DrillStep('改成否定（안）', '明天不去公司。', '내일 회사에 안 가요.'),
      DrillStep('去掉否定、改成問句（地點換成 어디）', '明天去哪裡？', '내일 어디에 가요?'),
    ],
  ),
  PatternDrill(
    id: 'eat_drink',
    title: '吃、喝',
    frame: '___을／를 ___아요／어요.',
    requiredPointIds: <String>['eul_reul', 'ayo_eoyo', 'e', 'eseo', 'at_eot'],
    steps: <DrillStep>[
      DrillStep('基本句', '吃麵包。', '빵을 먹어요.'),
      DrillStep('換受詞與動詞（沒有收尾音 → 를）', '喝咖啡。', '커피를 마셔요.'),
      DrillStep('加地點（에서）', '在咖啡店喝咖啡。', '카페에서 커피를 마셔요.'),
      DrillStep('加時間', '早上在咖啡店喝咖啡。', '아침에 카페에서 커피를 마셔요.'),
      DrillStep('換時間、改成過去式（어제 不加 에）', '昨天在咖啡店喝了咖啡。', '어제 카페에서 커피를 마셨어요.'),
    ],
  ),
  PatternDrill(
    id: 'want',
    title: '想要做…',
    frame: '___고 싶어요.',
    requiredPointIds: <String>[
      'go_sipeoyo',
      'e',
      'eul_reul',
      'jiman',
      'i_ga',
      'itda_eopda',
    ],
    steps: <DrillStep>[
      DrillStep('基本句', '我想去韓國。', '한국에 가고 싶어요.'),
      DrillStep('換成另一件事（에 → 를）', '我想學韓語。', '한국어를 배우고 싶어요.'),
      DrillStep('加時間', '明年想學韓語。', '내년에 한국어를 배우고 싶어요.'),
      DrillStep(
        '拿掉時間、接「但是」（-지만）',
        '想學韓語，但是沒有時間。',
        '한국어를 배우고 싶지만 시간이 없어요.',
      ),
      DrillStep('拿掉後半句、改成問句（한국어를 배우- → 뭐 하-）', '你想做什麼？', '뭐 하고 싶어요?'),
    ],
  ),
  PatternDrill(
    id: 'please',
    title: '請幫我…／請不要…',
    frame: '___아／어 주세요.',
    requiredPointIds: <String>['a_eo_juseyo', 'e', 'eul_reul', 'ji_maseyo'],
    steps: <DrillStep>[
      DrillStep('基本句', '請說慢一點。', '천천히 말해 주세요.'),
      DrillStep('換副詞', '請再說一次。', '다시 말해 주세요.'),
      DrillStep('副詞換成地點（여기에）、換動作', '請寫在這裡。', '여기에 써 주세요.'),
      DrillStep('地點換成受詞（사진을）、換動作', '請幫我拍照。', '사진을 찍어 주세요.'),
      DrillStep('改成「請不要」（-지 마세요）', '請不要拍照。', '사진을 찍지 마세요.'),
    ],
  ),
  PatternDrill(
    id: 'shall_we',
    title: '要不要一起…',
    frame: '같이 ___(으)ㄹ까요?',
    requiredPointIds: <String>['eul_kkayo', 'e', 'eul_reul', 'ayo_eoyo'],
    steps: <DrillStep>[
      DrillStep('基本句', '要一起去嗎？', '같이 갈까요?'),
      DrillStep('加目的地', '要一起去電影院嗎？', '같이 영화관에 갈까요?'),
      DrillStep('換成吃飯（有收尾音 → 을까요）', '要一起吃飯嗎？', '같이 밥을 먹을까요?'),
      DrillStep('加時間', '明天要一起吃飯嗎？', '내일 같이 밥을 먹을까요?'),
      DrillStep('回答（-아요／어요 也能表示「一起…吧」，見文法卡）', '好啊，明天一起吃吧。', '좋아요. 내일 같이 먹어요.'),
    ],
  ),
];
