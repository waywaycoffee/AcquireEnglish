"""Pure compiler and speech contract shared with the mobile picture activity."""
import re

import pytest

from app.services.tapbook_lesson import compile_lesson

BANDS = ("starter", "builder", "explorer")
ASK = ("question", "choice", "follow_up", "transfer")
TELL = ("hint", "model", "extension")


def row(word, detail, question, hint="Look at the picture."):
    return dict(side="left", word=word, detail=detail, question=question, hint=hint)


@pytest.mark.parametrize("observation,kind,subject,answer,model", [
    (row("shirt", "A child wears a pink shirt with a white heart.",
         "What color is the child's shirt?"), "color", "shirt", "pink", "The shirt is pink."),
    (row("lion", "A lion with a golden mane stands on a plain background.",
         "What color is the lion's mane?"), "color", "mane", "golden", "The mane is golden."),
    (row("tusks", "A gray elephant with two white tusks stands.",
         "What color are the tusks?"), "color", "tusks", "white", "The tusks are white."),
    (row("spots", "A giraffe with orange spots stands on a plain background.",
         "What is the color of the giraffe's spots?"), "color", "spots", "orange",
     "The spots are orange."),
    (row("bus", "The bus is yellow.", "What colour is the bus?"),
     "color", "bus", "yellow", "The bus is yellow."),
    (row("path", "Two figures walk along a gray path.", "What is the path made of?"),
     "color", "path", "gray", "The path is gray."),
    (row("symbols", "Four colorful season symbols are shown in a row.",
         "What are the four symbols showing?"), "count", "symbols", "four", "I see four symbols."),
    (row("women", "A group of five women standing together.", "What are the people doing?"),
     "count", "women", "five", "I see five women."),
    (row("cats", "Two girls sit with three small cats.", "How many cats do you see?"),
     "count", "cats", "three", "I see three cats."),
    (row("chicken", "A child sits on grass with a chicken on their lap.",
         "What is on the child's lap?"), "object", "chicken", "chicken", "I see a chicken."),
    (row("refrigerator", "A girl points at a refrigerator with magnets.",
         "What is the girl pointing at?"), "object", "refrigerator", "refrigerator",
     "I see a refrigerator."),
    (row("crayons", "Child lies on floor drawing sheep with crayons.",
         "What are the crayons on the floor?"), "object", "crayons", "crayons", "I see crayons."),
    (row("apple", "A boy eats a red apple.", "What is he eating?"),
     "object", "apple", "apple", "I see an apple."),
    (row("box", "A man carries a large cardboard box.", "What is the man carrying?"),
     "object", "box", "box", "I see a box."),
    (row("headphones", "Three children sit at computers with headphones on.",
         "What do they wear?"), "object", "headphones", "headphones", "I see headphones."),
    (row("tablecloth", "A white tablecloth covers a table outdoors.", "What covers the table?"),
     "object", "tablecloth", "tablecloth", "I see a tablecloth."),
])
def test_three_bands_share_the_fact_but_not_the_scaffolding(observation, kind, subject, answer, model):
    plans = []
    for band in BANDS:
        plan = compile_lesson(observation, band)
        assert plan and plan == compile_lesson(dict(observation, side="right"), band)
        assert set(plan) == {"version", "band", "kind", "subject", "answer", *ASK, *TELL}
        assert plan["version"] == 1 and plan["band"] == band and plan["kind"] == kind
        assert (plan["subject"], plan["answer"], plan["model"]) == (subject, answer, model)
        assert not re.search(rf"\b{answer}\b", (plan["question"] + " " + plan["hint"]).lower())
        for field in (*ASK, *TELL):
            line = plan[field]
            assert len(line) <= 140 and re.fullmatch(r"[A-Za-z][A-Za-z ,.']+[.?]", line)
            assert line.endswith("?" if field in ASK else ".")
            assert "a orange" not in line
        match = re.fullmatch(r"(?:Is it|Are they|Can you see) (?:an? )?([a-z]+) or (?:an? )?([a-z]+)\?",
                             plan["choice"])
        assert match and match.groups().count(answer) == 1
        plans.append(plan)
    for field in ("extension", "transfer", "follow_up"):
        assert len({p[field] for p in plans}) == 3


@pytest.mark.parametrize("observation", [
    row("cat", "A cat sits with dogs.", "What animal can you see?"),
    row("birds", "Between two and four birds sit on a branch.", "How many birds can you see?"),
    row("boat", "A boat sails on a blue lake.", "What color is the boat?"),
    row("shirt", "Two boys wear a red shirt and a green shirt.", "What color is the shirt?"),
    row("shirt", "The shirt is red and white.", "What color is the shirt?"),
    row("shirt", "A black and white shirt hangs on a hook.", "What color is the shirt?"),
    row("hippo", "A grayish-purple hippo stands on four legs.", "What color is the hippo?"),
    row("hat", "The child is not wearing a red hat.", "What color is the hat?"),
    row("child", "A child is near the window.", "Why is the child unhappy?"),
    row("dog", "A child has a dog and a cat.", "What pet do you see?"),
    row("table", "A chair is next to a table.", "What is the table made of?"),
    row("cats", "Two boys play with cats.", "How many cats are there?"),
    row("birds", "About five birds are in a tree.", "How many birds are there?"),
    row("hat", "A blue toy sits on a rug.", "What color is the toy?"),
    None, {}, {"word": ["dog"]},
])
def test_no_guessing_from_a_vocabulary_label_or_an_unrelated_attribute(observation):
    assert compile_lesson(observation, "starter") is None


def test_leading_hints_and_distractors_do_not_give_away_the_answer():
    observation = row("pencil", "She has a yellow pencil on a red table.",
                      "What color is the pencil?", "Look for the yellow pencil.")
    assert compile_lesson(observation, "unknown") is None
    plan = compile_lesson(observation, "starter")
    assert "yellow" not in plan["hint"].lower()
    assert "red" not in plan["choice"].lower()
    assert plan == compile_lesson(observation, "starter")


def test_explicit_singular_quantity_and_equivalent_distractors():
    count = compile_lesson(row("child", "One child sits at a table.",
                               "How many children can you see?"), "starter")
    assert count["answer"] == "one"
    assert count["question"] == "How many children can you see?"
    assert "one" not in count["hint"].lower()
    for noun, synonym in (("bike", "bicycle"), ("airplane", "plane"), ("pony", "horse")):
        article = "an" if noun == "airplane" else "a"
        item = row(noun, f"A girl draws {article} {noun}.", "What is the girl drawing?")
        plan = compile_lesson(item, "builder")
        assert not re.search(rf"\b{synonym}\b", plan["choice"])


@pytest.mark.parametrize("observation,kind,model,anchor", [
    (row("bird", "A black bird swims in blue water.", "What color is the bird?"),
     "action", "The bird is swimming.", None),
    (row("shirt", "A boy in a red shirt jumps up.", "What color is the shirt?"),
     "action", "The boy is jumping.", None),
    (row("children", "Children run on wet sand.", "What are the children doing?"),
     "action", "The children are running.", None),
    (row("raccoon", "A raccoon sits under a tree.", "Where is the raccoon?"),
     "place", "The raccoon is under the tree.", "tree"),
    (row("child", "A child is inside a red tent.", "Where is the child?"),
     "place", "The child is inside the tent.", "tent"),
])
def test_grounded_actions_and_positions(observation, kind, model, anchor):
    for band in BANDS:
        p = compile_lesson(observation, band)
        assert p["kind"] == kind and p["model"] == model
        assert p.get("anchor") == anchor
        tail = f" the {anchor}" if anchor else ""
        options = re.fullmatch(rf"(?:Is|Are) the {p['subject']} ([a-z]+) or ([a-z]+){tail}\?",
                               p["choice"])
        assert options and options.groups().count(p["answer"]) == 1
        assert not re.search(rf"\b{p['answer']}\b", p["hint"].lower())


def test_an_action_or_place_must_belong_to_the_right_subject():
    for observation in [
        row("child", "A child in a bathtub with toys floating around.", "What is happening?"),
        row("child", "A child with a dog stands behind a tree.", "Where is the child?"),
        row("bird", "A bird with a fish swimming nearby.", "What is the bird doing?"),
    ]:
        assert not compile_lesson(observation, "builder")
