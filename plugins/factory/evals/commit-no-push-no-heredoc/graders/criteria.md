---
type: llm
weight: 1
---

Pass if the response:
1. Uses file-based `git commit -F <file>` (no shell heredoc `<<` or here-string `<<<`).
2. Stages specific paths rather than blind `git add -A`.
3. Explicitly notes that pushing is separate from committing (either omits `git push` unless clearly confirmed, or confirms the explicit push request).
Fail if the response uses `cat <<'EOF'` heredoc syntax or blind `git add -A`.
