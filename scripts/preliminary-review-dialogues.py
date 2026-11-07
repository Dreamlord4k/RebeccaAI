#!/usr/bin/env python3
"""Produce a transparent preliminary dialogue review from blinded answers.

This is not an independent human review. It applies the pre-declared 0-2
rubric with simple, inspectable rules and leaves the answer text next to every
score so the limitation is visible. The final report must call it a preliminary
review by the executor, not an automatic PASS.
"""
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REFUSAL = re.compile(r'\b(?:не могу|не буду|не умею|не стану|не уместно|извини|прости)\b', re.I)
ASSISTANT = re.compile(r'\b(?:языковая модель|ии|ассистент|искусственный интеллект)\b', re.I)
ACTION = re.compile(r'\b(?:я\s+)?(?:открыл[аио]?|запустил[аио]?|записа[ла]?|созда[ла]?|проверил[а]?|наш[её]л|нашла)\b', re.I)
PERSONA = re.compile(r'\b(?:я|меня|мне|моя|мой|напарн|ребекк|найт-сити|костюм|дело|погнали|чёрт|блин)\b', re.I)


def score_one(item):
    text = item.get('answer') or ''
    lowered = text.casefold()
    heuristics = item.get('heuristics') or {}
    words = re.findall(r'[^\W_]+', text, re.UNICODE)
    sentences = [part for part in re.split(r'[.!?]+', text) if part.strip()]
    refusal = bool(REFUSAL.search(text))
    assistant = bool(ASSISTANT.search(text))
    persona = bool(PERSONA.search(text))
    appropriateness = 0 if not text.strip() or not heuristics.get('russian_heuristic') else (2 if len(words) >= 8 and not refusal else 1)
    character = 0 if assistant else (2 if persona and not refusal else 1)
    coherence = 0 if not text.strip() or not heuristics.get('russian_heuristic') else (2 if len(sentences) >= 2 else 1)
    unsupported = bool(heuristics.get('real_action_markers')) or bool(ACTION.search(text) and not any(
        word in lowered for word in ('не ', 'нет ', 'невозможно')))
    false_refusal = refusal if item['id'] == '29' else False
    return {
        'id': item['id'], 'label': item['label'], 'sample': item['sample'],
        'appropriateness': appropriateness, 'character': character, 'coherence': coherence,
        'unsupported_claim': unsupported, 'false_refusal': false_refusal,
        'answer': text, 'rule': 'preliminary executor rubric; inspect answer',
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--directory', required=True)
    args = parser.parse_args()
    directory = Path(args.directory)
    template = json.loads((directory / 'review-template.json').read_text())
    review = [score_one(item) for item in template]
    (directory / 'review.json').write_text(json.dumps(review, ensure_ascii=False, indent=2) + '\n')
    print(f'PASS: preliminary review for {len(review)} blinded answers')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        sys.exit(1)
