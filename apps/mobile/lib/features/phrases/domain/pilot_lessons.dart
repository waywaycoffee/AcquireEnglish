import 'teaching_skill.dart';

final _rows = {
  for (final line in _lessons.trim().split('\n'))
    line.split('|').first: line.split('|'),
};
final _cache = <String, TeachingSkill>{};
TeachingSkill? pilotSkill(String id, String phrase, String scene) {
  final row = _rows[id];
  if (row == null) return null;
  return _cache.putIfAbsent(id, () {
    final examples = <TeachingExample>[];
    for (final pair in row.skip(5)) {
      final parts = pair.split('=');
      final i = examples.length;
      examples.add(
        TeachingExample(
          '$id.$i',
          parts.first.replaceAll('~', '[$phrase]'),
          parts.last,
          scene,
          'L${i ~/ 2}',
          row[1],
          row[2],
        ),
      );
    }
    final core = examples.first.english;
    return TeachingSkill(
      id,
      phrase,
      examples,
      [
        FamilyStep(
          '听一听',
          '理解邀请或提示',
          '点头、指物或行动都可以',
          say: core,
          action: row[2],
          responses: [row[3]],
          follow: row[4],
        ),
        FamilyStep(
          '一起说',
          '试着跟读',
          '只说关键词也可以',
          say: core,
          action: row[2],
          responses: [core],
        ),
        FamilyStep(
          '换一句',
          '听懂另一种用法',
          '一起演一演新句子',
          say: examples[1].english,
          responses: [examples[1].english],
        ),
        FamilyStep(
          '轮流说',
          '完成一轮对话',
          '交换角色再试一次',
          say: core,
          action: row[2],
          responses: [row[3]],
          follow: row[4],
        ),
      ],
      guide: [
        row[1],
        core,
        '连起来说 $phrase',
        '先等孩子回应，再给示范',
        phrase,
        ...examples.skip(1).take(3).map((e) => e.english),
      ],
    );
  });
}

// ID | situation | gesture | response | follow-up | eight bilingual examples.
const _lessons = '''
pick.lift|整理玩具|指向地上的球，等孩子捡起|Here you are!|Can you put it in the box?|[Pick up] the red ball.=把红球捡起来。|He [picked] it [up].=他把它捡了起来。|Can you ~ the blocks?=你能捡起积木吗？|I'll ~ your pencil.=我来捡你的铅笔。|She [picked up] a leaf.=她捡起了一片叶子。|Please [pick] them [up].=请把它们捡起来。|We [picked up] the crayons.=我们捡起了蜡笔。|Who [picked up] my keys?=谁捡起了我的钥匙？
pick.collect|放学接送|用玩具车到校门口接小人|At the gate.|What time shall we meet?|I'll [pick] you [up] after school.=放学后我开车来接你。|Dad [picks] me [up] after school.=爸爸放学后开车接我。|Can you ~ Grandma?=你能去接奶奶吗？|Let's ~ Sam at six.=我们六点去接萨姆吧。|We [picked] her [up] at the station.=我们在车站接到了她。|Who will ~ the kids?=谁去接孩子们？|Please [pick] us [up] at the gate.=请到门口接我们。|She [picked] him [up] in her van.=她开面包车接了他。
pick.learn|听英文歌|哼一段熟悉的旋律，等孩子接词|Yes, two!|Which words do you remember?|Did you ~ any words from the song?=你听歌学到了什么词吗？|I [picked up] some Spanish in Madrid.=我在马德里学会了一些西班牙语。|We ~ phrases from cartoons.=我们看动画片学到一些短语。|She [picked up] a new tune.=她听会了一首新曲子。|Kids ~ accents quickly.=孩子很快就能学会口音。|He [picked up] a little French.=他学会了一点法语。|Did you ~ that joke at school?=这个笑话是你在学校听来的吗？|I [picked] it [up] from my sister.=我是跟姐姐学会的。
look.after|照顾玩偶|递给孩子玩偶和小毯子|Sure!|Is she sleepy?|Can you ~ Teddy?=你能照顾小熊吗？|I ~ my sister.=我照顾妹妹。|We ~ the class fish.=我们照顾班里的鱼。|Who will ~ our dog?=谁来照顾我们的狗？|She [looks after] the plants.=她照料花草。|Let's ~ the kitten.=我们照顾小猫吧。|Grandpa [looked after] me.=爷爷照顾了我。|Please ~ my bag.=请帮我看一下包。
look.for|找袜子|藏起一只袜子，指给孩子搜索范围|Here it is!|Where was it?|Let's ~ my sock.=我们找找我的袜子吧。|I need to ~ my pen.=我要找找钢笔。|We [looked for] our seats.=我们找了找座位。|Can you ~ the map?=你能找找地图吗？|They are [looking for] shells.=他们在找贝壳。|I'll ~ your hat.=我来找你的帽子。|What are you [looking for]?=你在找什么？|Mum [looks for] the keys.=妈妈在找钥匙。
give.up|拼图卡住|把拼图转个方向再试一次|I'll try again.|Does it fit now?|Don't ~ yet!=先别放弃！|I won't ~.=我不会放弃。|We almost [gave up].=我们差点放弃了。|Did he ~?=他放弃了吗？|She never [gives up].=她从不放弃。|It's too soon to ~.=现在放弃太早了。|Let's not ~ on this puzzle.=这幅拼图我们再试试吧。|They didn't ~ hope.=他们没有放弃希望。
decision|选早餐|摆出两种早餐，让孩子指选|Toast, please.|Would you like jam?|Let's ~ together.=我们一起做决定吧。|I need to ~.=我得做个决定。|Have you [made a decision]?=你做决定了吗？|We [made a decision] at lunch.=我们午饭时做了决定。|Can you ~ today?=你今天能做决定吗？|Take your time to ~.=慢慢做决定吧。|She [made a decision] about camp.=她对夏令营的事做了决定。|Who will ~ for the team?=谁来替队伍做决定？
break|画画间歇|放下画笔伸个懒腰|Good idea!|Shall we stretch?|Let's ~.=我们休息一下吧。|Can we ~ now?=现在能休息一下吗？|We [took a break] by the lake.=我们在湖边歇了一会儿。|It's time to ~.=该休息了。|I need to ~ from reading.=我需要放下书歇一会儿。|They [took a break] after lunch.=他们午饭后休息了一下。|She [takes a break] at ten.=她十点休息。|Why don't we ~ here?=我们在这里歇会儿好吗？
homework|放学回家|打开作业本，选择书桌|At my desk.|Which subject first?|Where do you ~?=你在哪里做作业？|We ~ together.=我们一起做作业。|I ~ before dinner.=我晚饭前做作业。|She [does homework] upstairs.=她在楼上做作业。|They [did homework] on the train.=他们在火车上做了作业。|Let's ~ after lunch.=午饭后做作业吧。|Do you ~ here?=你在这里写作业吗？|It's hard to ~ in the dark.=光线暗时很难做作业。
bed|起床整理|一起拉平被角|I'll help.|Where does the pillow go?|Let's ~.=我们整理床铺吧。|Can you ~?=你能铺床吗？|I [made the bed] this morning.=我早上铺了床。|Dad [makes the bed] every day.=爸爸每天铺床。|We forgot to ~.=我们忘了整理床铺。|I'll ~ after breakfast.=早饭后我来铺床。|Who [made the bed]?=谁铺的床？|Please ~ before we leave.=出门前请整理好床铺。
bus|计划出行|在地图上找到公交站|Over there!|Which bus do we need?|Where can we ~?=我们在哪里能赶上公交车？|We need to ~.=我们得赶公交车。|I [caught a bus] to school.=我坐上了去学校的公交车。|Let's ~ downtown.=我们坐公交去市中心吧。|She [catches a bus] at eight.=她八点赶公交车。|Can we ~ here?=我们能在这里坐公交车吗？|He ran to ~.=他跑去赶公交车。|They [caught a bus] home.=他们坐公交车回家了。
shower|运动回来|递出毛巾，指向浴室|OK!|Do you need a towel?|Time to ~!=该冲澡啦！|I'll ~ now.=我现在去冲澡。|He [took a shower] after soccer.=他踢完球冲了澡。|Can I ~ first?=我能先冲澡吗？|I ~ at night.=我晚上冲澡。|She [takes a shower] before bed.=她睡前冲澡。|Did you ~ at the pool?=你在游泳馆冲澡了吗？|We have time to ~.=我们有时间冲澡。
attention|看路标|用手指画出箭头的方向|Left!|What color is it?|[Pay attention to] the arrow.=注意箭头。|Please ~ the bell.=请注意听铃声。|We [paid attention to] the signs.=我们留意了标志。|I ~ the details.=我注意细节。|Let's ~ the rhythm.=我们注意一下节奏吧。|Did you ~ the ending?=你注意到结尾了吗？|She [pays attention to] every sound.=她留意每个声音。|Try to ~ the words.=试着留心听歌词。
time|提前收拾|把第二天的物品装进书包|My books!|What else can we pack?|Let's pack now to ~.=我们现在收拾好来节省时间吧。|This shortcut will ~.=这条近路能节省时间。|We [saved time] by walking.=我们步行省了时间。|Can we ~ here?=我们能在这里省点时间吗？|A list [saves time].=清单能省时间。|I cook ahead to ~.=我提前做饭来节省时间。|How do you ~?=你怎么节省时间？|They share the work to ~.=他们分工来节省时间。
mistake|核对画作|故意给小猫画五条腿|Five legs!|Can you fix it?|Did I ~?=我弄错了吗？|It's OK to ~.=犯错没关系。|We [made a mistake] on the map.=我们在地图上标错了。|I [made a mistake] in class.=我在课堂上犯了个错。|Anyone can ~.=谁都可能犯错。|She rarely [makes a mistake].=她很少出错。|What if I ~?=要是我犯错怎么办？|He [made a mistake] with the score.=他算错了分数。
photos|公园留影|用手比出取景框|The ducks!|Can you see them both?|Let's ~ of the ducks.=我们给鸭子拍照吧。|May I ~ here?=我可以在这里拍照吗？|We [took photos] at school.=我们在学校拍了照。|Dad [takes photos] of birds.=爸爸给鸟拍照。|I love to ~.=我喜欢拍照。|Who [took photos] at the party?=谁在聚会上拍了照？|Please don't ~ inside.=室内请勿拍照。|Can you ~ for us?=你能帮我们拍照吗？
dishes|饭后收拾|递过塑料盘和抹布|I'll dry them.|Which plate is clean?|Let's ~.=我们洗碗吧。|I ~ after dinner.=我晚饭后洗碗。|Who will ~?=谁来洗碗？|She [did the dishes] yesterday.=她昨天洗了碗。|We can ~ together.=我们能一起洗碗。|He [does the dishes] on Fridays.=他每周五洗碗。|Did you ~ yet?=你洗碗了吗？|I'll ~ tonight.=今晚我来洗碗。
good|才艺展示|拍个节拍让孩子模仿|I can sing!|Can you show me?|What [are you good at]?=你擅长什么？|I [am good at] drawing.=我擅长画画。|She [is good at] chess.=她擅长下棋。|They [are good at] swimming.=他们擅长游泳。|Can I ~ both?=我能两样都擅长吗？|We [are good at] puzzles.=我们擅长拼图。|He [is good at] telling jokes.=他擅长讲笑话。|I'd love to ~ math.=我希望能学好数学。
proud|展示作品|举起画作，向孩子竖拇指|Thanks!|Which part do you like?|I [am proud of] you.=我为你自豪。|You can ~ your work.=你可以为自己的作品自豪。|We [are proud of] our team.=我们为队伍骄傲。|She [is proud of] her garden.=她为自己的花园自豪。|He [is proud of] his son.=他为儿子骄傲。|They [are proud of] their school.=他们为学校自豪。|I [am proud of] my painting.=我为自己的画自豪。|You should ~ yourself.=你应该为自己骄傲。
ready|准备野餐|打开野餐篮让孩子检查|Almost!|What do we still need?|[Are you ready for] our picnic?=你准备好去野餐了吗？|I [am ready for] school.=我准备好上学了。|We [are ready for] lunch.=我们准备好吃午饭了。|She will ~ the race.=她会为比赛做好准备。|He [is ready for] bed.=他准备好睡觉了。|They [are ready for] the show.=他们准备好演出了。|I'll ~ class soon.=我很快就准备好上课了。|You must ~ rain.=你得做好下雨的准备。
interested|挑选图书|摆出太空和动物两本书|I like stars.|Shall we read this one?|[Are you interested in] space?=你对太空感兴趣吗？|I [am interested in] bugs.=我对昆虫感兴趣。|She [is interested in] art.=她对美术感兴趣。|We [are interested in] music.=我们对音乐感兴趣。|He might ~ this book.=他可能对这本书感兴趣。|They [are interested in] dinosaurs.=他们对恐龙感兴趣。|You may ~ robots.=你也许对机器人感兴趣。|I [am interested in] learning to skate.=我有兴趣学滑冰。
afraid|睡前陪伴|把夜灯放在手边，等孩子选择|A little.|Shall I leave the light on?|[Are you afraid of] the dark?=你怕黑吗？|I [am afraid of] spiders.=我怕蜘蛛。|She [is afraid of] heights.=她怕高。|It's OK to ~ thunder.=怕打雷也没关系。|We [are afraid of] getting lost.=我们怕迷路。|He [is afraid of] big dogs.=他怕大狗。|They might ~ the noise.=他们可能害怕这种噪音。|I used to ~ water.=我以前怕水。
late|出门看钟|拨动玩具时钟，演示快迟到|Let's go!|Where is your bag?|We might ~ school.=我们上学可能会迟到。|I [am late for] class.=我上课迟到了。|Don't ~ dinner.=晚饭别迟到。|She [was late for] practice.=她训练迟到了。|They [were late for] the show.=他们看演出迟到了。|Will we ~ the party?=我们去聚会会迟到吗？|He [is late for] work.=他上班迟到了。|I'll try not to ~ lunch.=我会尽量准时来吃午饭。
front|玩具摆位|把熊和盒子放在桌上|Like this?|Where is Teddy now?|Put Teddy ~ the box.=把小熊放到盒子前面。|Stand ~ me.=站到我前面。|We met ~ the school.=我们在学校门前见了面。|A dog sat ~ the gate.=一只狗坐在门前。|Wait ~ the shop.=在店门前等。|She sits ~ Ben.=她坐在本前面。|There's a tree ~ our house.=我们家门前有棵树。|Who is ~ you?=谁在你前面？
way|上学路上|用手指在地图上走一遍|A bridge!|What comes next?|What do you see ~ school?=去学校的路上你看到了什么？|We sang ~ the park.=我们在去公园的路上唱了歌。|I met Jo ~ class.=我在去上课的路上遇到了乔。|It rained ~ the zoo.=去动物园的路上下雨了。|Let's stop ~ the lake.=去湖边的路上停一下吧。|We got lost ~ camp.=我们在去营地的路上迷路了。|She slept ~ the beach.=她在去海滩的路上睡着了。|I read ~ work.=我在上班路上看书。
mind|餐桌请求|指向纸巾，伸手等待|Here you go.|Thank you!|[Would you mind] passing a napkin?=能请你递张纸巾吗？|[Would you mind] waiting?=可以请你等一下吗？|[Would you mind] moving over?=能往旁边挪一下吗？|[Would you mind] if I sat here?=介意我坐这里吗？|[Would you mind] closing the door?=能请你关门吗？|[Would you mind] helping us?=能帮帮我们吗？|[Would you mind] speaking slowly?=能说慢点吗？|[Would you mind] sharing?=你愿意分享吗？
about|挑选水果|举起两个水果供选择|Yes, please.|Would you like a slice?|[How about] an apple?=来个苹果怎么样？|[How about] a walk?=去散步好吗？|[How about] this one?=这个怎么样？|[How about] playing outside?=出去玩怎么样？|[How about] tomorrow?=明天怎么样？|[How about] some water?=喝点水好吗？|[How about] a story?=听个故事好吗？|[How about] taking turns?=我们轮流来好吗？
like|模拟点餐|拿起玩具菜单，轮流当顾客|Here you are.|What would you like?|~ some soup, please.=我想要点汤，谢谢。|~ a ticket, please.=我想买一张票。|~ to try it.=我想试试。|~ a blue pen.=我想要一支蓝笔。|~ to sit here.=我想坐在这里。|~ some more rice.=我想再要点米饭。|~ to play too.=我也想玩。|~ a glass of water.=我想要一杯水。
help|一起收纳|指向收纳箱，伸手示意帮忙|Yes, please.|Where should this go?|[Can I help] you tidy up?=我可以帮你收拾吗？|[Can I help] with dinner?=我能帮忙做晚饭吗？|[Can I help] carry that?=我能帮忙拿那个吗？|[Can I help] you pack?=我可以帮你打包吗？|[Can I help] with the bags?=我能帮忙拿包吗？|[Can I help] set the table?=我能帮忙摆餐具吗？|[Can I help] you find it?=我能帮你找吗？|[Can I help] feed the ducks?=我可以帮忙喂鸭子吗？
''';
