# 剑桥整套模考与素材对接

入口在「学学 → 剑桥英语 → 备考中心 → 套卷与报告」。首次可点「开始摸底」，也可展开任意一套选「整套模考」。原有分卷练习另存进度。整套模考按账号、级别与首卷 ID 在本机保存最近一次作答，重考需确认覆盖。换设备同步代码不会迁移答卷。

## 题库字段

继续使用 `papers/v1/{ket,pet,fce}.json`，保留 schema 1、现有套卷 ID、题序、keys、原页和音轨。不要把已发 ID 用于不同套卷。以下是 section 的增量字段示例，示例数据仅用于说明格式。

```json
{
  "passage": "The train leaves at eight.",
  "questions": [
    {
      "stem": "When does the train leave?",
      "options": ["At seven", "At eight", "At nine"],
      "explanation": "题目问发车时间。",
      "evidence": "原句中的 at eight 表示八点。",
      "distractors": "七点和九点均与原句不符。",
      "audioTrack": 0,
      "startMs": 1200,
      "endMs": 5400
    }
  ]
}
```

- questions 与本 Part 的 keys 必须一一对应。缺项用空对象占位，数组长度或元素类型错误时整组回退到原页。
- options 仅用于选择题，按 A 至 H 排列，长度必须等于 mode。不要重复写选项字母。主观题仍由 keys 提供任务说明。
- passage、stem 和 options 作答时可见，不得包含答案提示。其余教学内容交卷后展示。仅填入校验过的字段。
- audioTrack 从 0 起，指向本卷 audio 数组。起止时间均为该音轨内的毫秒值。无可靠时间戳时省略三项。每卷的完整音轨按所列顺序播放一遍，录音内的重复内容由素材提供。
- 这是本地训练，参考答案随目录下发。不能用作有监考要求的正式考试。

## 评估与复测

阅读、听力和 B2 英语运用参考[剑桥练习卷换算表](https://www.cambridgeenglish.org/images/210434-converting-practice-test-scores-to-cambridge-english-scale-scores.pdf)的分项锚点。B2 阅读第 5、6 部分按双分处理，英语运用第 4 部分仅完全匹配给两分。主观题提交文字后由云端返回训练反馈，未评分、发音和互动能力均不推断。每周日与每月 1 日的任务在打开页面时推荐，无定时推送。

在 apps/mobile 运行以下命令。设置 CAMBRIDGE_TEST_DIR 指向含三个等级线上 JSON 的目录可启用全量题库测试。

```sh
flutter test --no-pub test/features/cambridge/cambridge_session_test.dart test/features/cambridge/cambridge_paper_test.dart test/features/cambridge/guided_plan_test.dart
```

真机验收时检查退出后继续倒计时、听力断线续播、末卷交卷、账号隔离、AI 异常重试和重练后原始成绩不变。
