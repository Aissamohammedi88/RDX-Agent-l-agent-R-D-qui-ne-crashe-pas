#!/usr/bin/env bash
# RDX : remplace le cerveau GLM (CLI z-ai, payant) par 4 IA gratuites sans cle
set -u
P=~/rdx-test/src/rdx-agent; L="$P/rdx/llm.py"
cd "$P" || { echo "ECHEC : $P introuvable (lance d'abord test-rdx.sh)"; exit 1; }
export PYTHONPATH="$P"
[ -f "$L.avant-ia-gratuite" ] || cp "$L" "$L.avant-ia-gratuite"   # restaurer : cp rdx/llm.py.avant-ia-gratuite rdx/llm.py
cp "$L.avant-ia-gratuite" "$L"                                    # repart toujours de l'original
cat >> "$L" <<'PY'
# ===== IA GRATUITES SANS CLE (remplace le CLI z-ai / GLM) =====
# Cascade : HF Space Llama 3.2 -> LLM7 -> mlvoca -> Pollinations. Aucune cle.
import urllib.request as _ur

def _free_http(url, payload=None, timeout=60.0):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    req = _ur.Request(url, data=data, headers={"Content-Type": "application/json", "User-Agent": "rdx-agent/1.0"})
    with _ur.urlopen(req, timeout=timeout) as r:
        return r.read().decode("utf-8", "replace")

def _free_clean(s):
    return re.sub(r"<think>[\s\S]*?</think>", "", str(s or "")).strip()

def _free_hf(system, user):
    H = "https://huggingface-projects-llama-3-2-3b-instruct.hf.space/gradio_api/call/generate"
    eid = json.loads(_free_http(H, {"data": [system + "\n\n" + user, 1024, 0.6, 0.9, 50, 1.2]}, 30))["event_id"]
    m = re.search(r"event: complete\ndata: (.*)", _free_http(H + "/" + eid, None, 120))
    if not m:
        raise ValueError("HF pas de reponse")
    return _free_clean(json.loads(m.group(1))[0])

def _free_llm7(system, user):
    j = json.loads(_free_http("https://api.llm7.io/v1/chat/completions", {"model": "mistral-Nemo-Instruct-2407", "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}, 60))
    return _free_clean(j["choices"][0]["message"]["content"])

def _free_mlvoca(system, user):
    j = json.loads(_free_http("https://mlvoca.com/api/generate", {"model": "deepseek-r1:1.5b", "prompt": system + "\n\n" + user, "stream": False}, 120))
    return _free_clean(j["response"])

def _free_pollinations(system, user):
    j = json.loads(_free_http("https://text.pollinations.ai/openai", {"model": "openai", "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}, 60))
    return _free_clean(j["choices"][0]["message"]["content"])

_FREE_PROVIDERS = [("HF-Llama3.2", _free_hf), ("LLM7", _free_llm7), ("mlvoca", _free_mlvoca), ("Pollinations", _free_pollinations)]

class FreeAIBackend(GLMBackend):
    """Meme logique que GLMBackend (prompt, parsing EXPR:, repli []), mais
    le cerveau passe par 4 IA gratuites sans cle au lieu du CLI z-ai."""
    name = "free-ia"

    def __init__(self, n: int = 8, timeout: float = 120.0, binary: str = ""):
        super().__init__(n=n, timeout=timeout, binary=binary)

    @staticmethod
    def available() -> bool:
        return True

    def _call_cli(self, system: str, user: str) -> str:
        errs = []
        for pname, fn in _FREE_PROVIDERS:
            try:
                text = fn(system, user)
                if not re.search(r"EXPR[::]", text or ""):
                    raise ValueError("pas de ligne EXPR:")
                print(f"[rdx] cerveau : reponse par {pname}", file=sys.stderr)
                # petits modeles : ROC/SMA en majuscules -> noms de l'agent en minuscules
                return re.sub(r"(EXPR[::]\s*)(.+)", lambda m: m.group(1) + m.group(2).lower(), text)
            except Exception as exc:
                errs.append(f"{pname}: {type(exc).__name__}: {exc}")
                print(f"[rdx] {pname} echec -> suivant ({exc})", file=sys.stderr)
        raise RuntimeError("toutes les IA gratuites en echec : " + " | ".join(errs))

# get_backend() cherche GLMBackend au moment de l'appel : on le remplace ici.
GLMBackend = FreeAIBackend
# ===== FIN IA GRATUITES =====
PY
echo "=== 1. Compilation ==="; python3 -m py_compile "$L" && echo "OK llm.py compile" || { cp "$L.avant-ia-gratuite" "$L"; echo "ECHEC -> original restaure"; exit 1; }
echo "=== 2. Les 5 tests de l'agent (mode heuristique, sans reseau) ==="
RDX_LLM=heuristic python3 scripts/selftest.py | tail -3
echo "=== 3. Test du cerveau seul (4 IA gratuites) ==="
python3 - <<'T'
from rdx.llm import get_backend
b = get_backend("glm"); print("cerveau :", b.name)
ex = b.propose({"goal": "facteur de reversion", "schema": "colonnes close, volume ; fonctions roc(x,n), sma(x,n), ema(x,n), std(x,n), zscore(x,n), rank(x,n), corr(x,y,n)", "top": [], "failures": [], "n": 5})
print(len(ex), "expression(s) :"); [print("  ", e) for e in ex]
T
echo "=== 4. Vrai run avec le cerveau IA (2 iterations) ==="
RDX_LLM=glm timeout 900 python3 -m rdx run --goal "Miner un facteur de reversion robuste" --iters 2 2>&1 | grep -E "cerveau|echec|propose|champion|statut|fitness=" | head -20
