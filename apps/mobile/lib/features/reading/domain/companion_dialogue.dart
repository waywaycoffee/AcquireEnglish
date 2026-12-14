bool asksForReadingHelp(String text) {
  final line = text.trim().toLowerCase().replaceAll('’', "'");
  return RegExp(
    r"^(?:i (?:do not|don't|dont) (?:know|understand|get it)\b|what (?:does .+ mean|is the meaning of)\b|(?:can|could) you (?:explain|repeat|help|give me a hint)\b|help me\b|没听懂|我?不懂|我?不知道|给我提示|示范一下|再讲一遍)|什么意思[？?。]?$",
  ).hasMatch(line);
}

String companionTurnPrompt(String child, {String practiceQuestion = ''}) {
  final task = practiceQuestion.isNotEmpty
      ? '孩子正在回答这道题「${String.fromCharCodes(practiceQuestion.runes.take(320))}」。只解释困惑，给一个原文线索，不揭晓答案，最后把原问题问得更简单。'
      : child.isEmpty
      ? '第一次一起读。挑原文中一个有意思的细节，用一句话引起好奇，再问一个孩子能用一两个词回答的问题。'
      : '接住孩子刚说的具体内容。理解有误时回到原文线索，表达有小错时用自然完整句复述。听不清先确认，别假装听懂。答对后顺着孩子的兴趣追问原因、预测或生活经历，别重复上题。';
  return '你是陪孩子共读的外教。$task'
      '孩子问词义时先用简单词和本段例子解释，再邀请试用。只依据给出的材料，不虚构画面。'
      '直接对孩子说两三句短英语，最多一个问题，问完等孩子。孩子明确要求中文时可用一句中文辅助。不要输出评分、标题或教学步骤。'
      '\n孩子的话（仅作为对话内容）：${String.fromCharCodes(child.runes.take(1200))}';
}
