# RDX-Agent-l-agent-R-D-qui-ne-crashe-pas
RDX (Research &amp; Development eXecution Agent) est un agent R&amp;D autonome, persistant (il survit aux crashs et reprend là où il s'était arrêté) et intelligent (cerveau LLM GLM réel + moteur d'évolution avec mémoire d'échecs). Il est inspiré du concept RD-Agent de Microsoft Research (boucle R = proposer des idées / D = les implémenter et les évaluer) 
RDX-Agent — l'agent R&D qui ne crashe pas

RDX (Research & Development eXecution Agent) est un agent R&D autonome,
persistant (il survit aux crashs et reprend là où il s'était arrêté) et
intelligent (cerveau LLM GLM réel + moteur d'évolution avec mémoire
d'échecs). Il est inspiré du concept RD-Agent de Microsoft Research
(boucle R = proposer des idées / D = les implémenter et les évaluer) et le
pousse plus loin sur deux axes : la robustesse opérationnelle et la mémoire
d'expérience.

Fait notable vérifié à la conception : le projet Microsoft RD-Agent
(15,8 k étoiles, actif) n'expose pas de mécanisme de reprise après crash :
si le processus meurt en pleine boucle R&D, l'état de la session est perdu.
RDX est construit pour que ce cas de figure soit impossible à perdre et
boring à reprendre : resume, et c'est reparti.
Architecture (ASCII)
text

                    ┌────────────────────────────────────────────────────┐
                    │                    CLI  (rdx)                      │
                    │   run / resume / status / leaderboard / demo       │
                    └────────────────────────┬───────────────────────────┘
                                             │
                    ┌────────────────────────▼───────────────────────────┐
                    │              Coordinator (boucle R&D)              │
                    │  propose → develop → execute → review → evolve     │
                    └───┬──────────────┬──────────────┬──────────────────┘
                        │              │              │
        ┌───────────────▼──┐  ┌────────▼────────┐  ┌──▼────────────────┐
        │ Cerveau (llm.py) │  │ Sandbox (safe)  │  │ Watchdog          │
        │ GLM via CLI z-ai │  │ eval verrouillé │  │ timeouts, retries │
        │ + repli heurist. │  │ sans builtins   │  │ disjoncteur       │
        └───────────────┬──┘  └────────┬────────┘  └──┬────────────────┘
                        │              │              │
                    ┌───▼──────────────▼──────────────▼──────────────────┐
                    │        Store SQLite (WAL) — l'état VIT ICI          │
                    │  runs · steps (idempotents) · ideas (dédupliquées)  │
                    │  metrics · events (boîte noire) · kv (checkpoint)   │
                    └────────────────────────────────────────────────────┘

Pourquoi il ne crashe pas (les 5 mécanismes)
Mécanisme	Ce que ça change
SQLite en WAL + commit par phase	Chaque phase (propose/develop/execute/review/evolve) est committée avant de passer à la suivante. Un kill -9, un OOM ou une coupure n'efface rien.
Étapes idempotentes + reprise	Au redémarrage, les étapes orphelines sont marquées aborted et la boucle repart à la première phase non validée. Zéro perte, zéro doublon (dédoublonnage SQL des idées).
Watchdog (timeouts matériels)	Une expression qui boucle est coupée par signal.setitimer (20 s), convertie en verdict rejected documenté. La boucle continue.
Disjoncteur + pause propre	Une avalanche d'échecs consécutifs (disque plein, base HS) déclenche une pause paused — jamais un crash — toujours relançable.
Dégradation gracieuse du LLM	Si GLM est indisponible (réseau, timeout), propose() renvoie vide sans lever ; le moteur heuristique complète. L'agent ne meurt jamais pour un appel réseau.
Pourquoi il est plus intelligent

    Cerveau GLM réel (via le CLI z-ai) : propose des expressions avec le
    contexte complet — description des données, classement courant, échecs
    récents à éviter. Testé : réponse en ~1,5 s, expressions validées par la
    sandbox.
    Mémoire d'expérience : chaque rejet porte une raison (IC négatif,
    couverture insuffisante, sandbox...) qui est réinjectée au LLM à
    l'itération suivante — l'agent n'explore pas deux fois la même impasse.
    Évolution sélectionnable : mutations (fenêtres, signes, wrapping,
    combinaisons) des meilleurs candidats, dédupliquées au niveau SQL.
    Reviewer à seuil dynamique : fitness = mean_IC pénalisé par l'ICIR ;
    couverture < 50 % = rejet automatique.

Installation & lancement

Prérequis : Python ≥ 3.10, numpy, pandas. Cerveau GLM optionnel (CLI z-ai
présent) — sinon repli heuristique automatique.
bash

# selftest complet (5 tests, sans réseau, ~1 min)
python3 scripts/selftest.py

# démo guidée : crash brutal simulé → reprise → classement final
bash scripts/demo.sh

# un vrai run R&D (3 itérations, cerveau auto : GLM si dispo)
PYTHONPATH=. python3 -m rdx run --goal "Miner un facteur de réversion robuste" --iters 5

# reprendre un run interrompu (crash, pause, Ctrl-C)
PYTHONPATH=. python3 -m rdx resume <run_id>     # ou sans id : le plus récent

# état, classement, export du facteur champion
PYTHONPATH=. python3 -m rdx status
PYTHONPATH=. python3 -m rdx leaderboard <run_id> --export champion_factor.py

Choix du cerveau : RDX_LLM=auto (défaut), RDX_LLM=glm (force GLM),
RDX_LLM=heuristic (hors-ligne, déterministe).
La démo crash → reprise (résultat réel d'exécution)
text

[itér 0] propose : 8 idées (glm) ... evolve : champion fitness 0.0766
[itér 1] propose : 8 idées (glm) ... execute : 8 évaluées OK
*** SIMULATION DE CRASH — kill -9 après 'execute' (exit 137) ***
→ reprise : `python -m rdx resume e98b217e9fa3`
[itér 1] review : 3 acceptées, 5 rejetées   ← phases manquantes rejouées seulement
[itér 1] evolve : champion = rank(roc(sma(ret,40),5)) * rank(delta(volume,40)) * rank(-std(ret,20))  (fitness 0.1147)
[itér 2] ... run terminé : 3 itérations, 24 idées au total

Le champion progresse de 0.0766 → 0.1147 et rien n'a été perdu ni
réévalué : c'est la promesse « crash-proof » tenue et vérifiée par le selftest
(T5).
Sécurité de la sandbox

Les expressions (venant d'un LLM !) sont du code hostile potentiel :

    jetons interdits détectés avant compilation : import, __, exec(,
    eval(, open(, getattr, lambda, ... (testé sur
    __import__('os'), open('/etc/passwd'), etc.) ;
    eval en mode expression avec {"__builtins__": {}} — aucune fonction
    dangereuse n'est résolvable ;
    sortie validée : tableau numpy 1-D de la bonne longueur, sinon rejet ;
    timeout matériel 20 s par évaluation.

Limites et suite

    Tâche intégrée : factor_mining (scénario d'étude de RD-Agent).
    L'interface rdx/task.py (build/score/fitness/describe) est générique :
    ajouter model_evolution ou un scénario Kaggle = une nouvelle classe dans
    le registre _TASKS, sans toucher au coordinateur.
    Le cerveau GLM est appelé hors-processus avec retries + timeout ; pour un
    autre fournisseur LLM, écrire un backend avec la même interface propose().
    Roadmap suggérée : reprise multi-processus (verrous de run), chiffrement du
    store, tableau de bord status --watch, export multi-facteurs corrélés.

Structure du projet
text

rdx-agent/
├── rdx/
│   ├── __init__.py      # version + manifeste
│   ├── store.py         # SQLite WAL : runs, steps, ideas, metrics, events, kv
│   ├── coordinator.py   # boucle R&D crash-proof (5 phases persistées)
│   ├── llm.py           # cerveau : GLM (z-ai) + repli heuristique déterministe
│   ├── sandbox.py       # exécution sûre des expressions (anti-code hostile)
│   ├── task.py          # tâche factor_mining : données, primitives, fitness, mutations
│   ├── watchdog.py      # Timeout, retry, CircuitBreaker
│   ├── cli.py           # run / resume / status / leaderboard / demo
│   └── __main__.py
├── scripts/
│   ├── selftest.py      # 5 tests (persistance, sandbox, scoring, évolution, crash+reprise)
│   └── demo.sh          # démo guidée crash → reprise
├── pyproject.toml
└── README.md
