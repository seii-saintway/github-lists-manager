#!/bin/bash
# This script adds repositories to existing GitHub Lists based on starred_repositories.md
# Make sure you are logged in with `gh auth login` before running this script.
# Also ensure that the lists have been manually created on GitHub with the exact names below.

# Use bash 4+ features if available, otherwise use alternative approach
if [[ ${BASH_VERSION%%.*} -ge 4 ]]; then
    declare -A LIST_ID_CACHE
    USE_ASSOCIATIVE_ARRAY=true
else
    USE_ASSOCIATIVE_ARRAY=false
    CACHE_FILE="/tmp/gh_list_cache_$$"
fi

set -e

# Check if required tools are installed
if ! command -v gh &> /dev/null; then
    echo "Error: GitHub CLI (gh) is not installed. Please install it first."
    exit 1
fi

if ! command -v jq &> /dev/null; then
    echo "Error: jq is not installed. Please install it first."
    echo "  On macOS: brew install jq"
    echo "  On Ubuntu/Debian: sudo apt-get install jq"
    echo "  On CentOS/RHEL: sudo yum install jq"
    exit 1
fi

# Check if user is authenticated with GitHub
if ! gh auth status &> /dev/null; then
    echo "Error: Not authenticated with GitHub. Please run 'gh auth login' first."
    exit 1
fi

# Check if user has the required 'user' scope
if ! gh auth status | grep -q 'user'; then
    echo "Error: Missing required 'user' scope for GitHub CLI."
    echo "Please run: gh auth refresh -h github.com -s user"
    echo "This scope is required to manage repository lists."
    exit 1
fi

echo "Adding repositories to existing GitHub Lists..."
echo "Note: Lists will be automatically detected by name. Create them first at https://github.com/stars"
echo ""

# Cache for list IDs is initialized above based on bash version

# Function to create a new list if it doesn't exist using GraphQL
create_list_if_missing() {
    local list_name="$1"
    
    echo "Creating list '$list_name'..."
    
    # Create the list using GraphQL mutation
    local create_result
    create_result=$(gh api graphql --field query="mutation { createUserList(input: { name: \"$list_name\", description: \"Auto-created list for $list_name repositories\" }) { list { id name } } }" 2>/dev/null)
    
    if [[ $? -eq 0 ]]; then
        local new_list_id
        new_list_id=$(echo "$create_result" | jq -r '.data.createUserList.list.id')
        if [[ "$new_list_id" != "null" && -n "$new_list_id" ]]; then
            if [[ "$USE_ASSOCIATIVE_ARRAY" == "true" ]]; then
                LIST_ID_CACHE[$list_name]="$new_list_id"
            else
                echo "$list_name:$new_list_id" >> "$CACHE_FILE"
            fi
            echo "✓ Created list '$list_name' with ID: $new_list_id"
            return 0
        fi
    fi
    
    echo "✗ Failed to create list '$list_name'"
    return 1
}

# Function to get list ID by name using GraphQL
get_list_id() {
    local list_name="$1"
    
    # Check if we already have this ID cached
    if [[ "$USE_ASSOCIATIVE_ARRAY" == "true" ]]; then
        if [[ -n "${LIST_ID_CACHE[$list_name]}" ]]; then
            echo "${LIST_ID_CACHE[$list_name]}"
            return 0
        fi
    else
        if [[ -f "$CACHE_FILE" ]] && grep -q "^$list_name:" "$CACHE_FILE"; then
            grep "^$list_name:" "$CACHE_FILE" | cut -d: -f2
            return 0
        fi
    fi
    
    # Get all user lists using GraphQL and find the one with matching name
    local lists_json
    lists_json=$(gh api graphql --field query='{ viewer { lists(first: 100) { nodes { id name } } } }' 2>/dev/null)
    
    if [[ $? -ne 0 ]]; then
        echo "Error: Failed to retrieve user lists. Make sure you have proper permissions." >&2
        return 1
    fi
    
    # Parse JSON to find list ID by name
    local list_id
    list_id=$(echo "$lists_json" | jq -r ".data.viewer.lists.nodes[] | select(.name == \"$list_name\") | .id" 2>/dev/null)
    
    if [[ -z "$list_id" || "$list_id" == "null" ]]; then
        echo "List '$list_name' not found. Attempting to create it..."
        if create_list_if_missing "$list_name"; then
            if [[ "$USE_ASSOCIATIVE_ARRAY" == "true" ]]; then
                list_id="${LIST_ID_CACHE[$list_name]}"
            else
                list_id=$(grep "^$list_name:" "$CACHE_FILE" | cut -d: -f2)
            fi
        else
            echo "Error: Failed to create list '$list_name'" >&2
            return 1
        fi
    fi
    
    # Cache the result
    if [[ "$USE_ASSOCIATIVE_ARRAY" == "true" ]]; then
        LIST_ID_CACHE[$list_name]="$list_id"
    else
        echo "$list_name:$list_id" >> "$CACHE_FILE"
    fi
    echo "$list_id"
    return 0
}

# Function to add repository to list using GraphQL
add_repo_to_list() {
    local list_name="$1"
    local repo="$2"
    
    echo "Adding $repo to list '$list_name'..."
    
    # Get the list ID for this list name
    local list_id
    list_id=$(get_list_id "$list_name")
    
    if [[ $? -ne 0 ]]; then
        echo "Skipping $repo due to list ID retrieval error"
        return 1
    fi
    
    # Get repository ID first
    local owner="${repo%/*}"
    local repo_name="${repo#*/}"
    local repo_id
    repo_id=$(gh api graphql --field query="{ repository(owner: \"$owner\", name: \"$repo_name\") { id } }" 2>/dev/null | jq -r '.data.repository.id')
    
    if [[ -z "$repo_id" || "$repo_id" == "null" ]]; then
        echo "✗ Repository $repo not found or inaccessible"
        return 1
    fi
    
    # Add repository to the list using updateUserListsForItem mutation
    local mutation_result
    mutation_result=$(gh api graphql --field query="mutation { updateUserListsForItem(input: { itemId: \"$repo_id\", listIds: [\"$list_id\"] }) { item { ... on Repository { nameWithOwner } } } }" 2>/dev/null)
    
    if [[ $? -eq 0 ]]; then
        local added_repo
        added_repo=$(echo "$mutation_result" | jq -r '.data.updateUserListsForItem.item.nameWithOwner')
        if [[ "$added_repo" == "$repo" ]]; then
            echo "✓ Successfully added $repo to '$list_name'"
            return 0
        fi
    fi
    
    echo "✗ Failed to add $repo to '$list_name'"
    return 1
}

# ML - LLMs & Agents
add_repo_to_list 'ML - LLMs & Agents' openai/gpt-oss
add_repo_to_list 'ML - LLMs & Agents' google-gemini/gemini-cli
add_repo_to_list 'ML - LLMs & Agents' axolotl-ai-cloud/axolotl
add_repo_to_list 'ML - LLMs & Agents' yizhongw/self-instruct
add_repo_to_list 'ML - LLMs & Agents' OptimalScale/LMFlow
add_repo_to_list 'ML - LLMs & Agents' microsoft/autogen
add_repo_to_list 'ML - LLMs & Agents' MineDojo/Voyager
add_repo_to_list 'ML - LLMs & Agents' TransformerOptimus/SuperAGI
add_repo_to_list 'ML - LLMs & Agents' ShengranHu/Thought-Cloning
add_repo_to_list 'ML - LLMs & Agents' AntonOsika/gpt-engineer
add_repo_to_list 'ML - LLMs & Agents' ricklamers/shell-ai
add_repo_to_list 'ML - LLMs & Agents' muellerberndt/mini-agi
add_repo_to_list 'ML - LLMs & Agents' camel-ai/camel
add_repo_to_list 'ML - LLMs & Agents' chatchat-space/Langchain-Chatchat
add_repo_to_list 'ML - LLMs & Agents' ninehills/chatglm-openai-api
add_repo_to_list 'ML - LLMs & Agents' Vision-CAIR/MiniGPT-4
add_repo_to_list 'ML - LLMs & Agents' Stability-AI/StableLM
add_repo_to_list 'ML - LLMs & Agents' zai-org/ChatGLM-6B
add_repo_to_list 'ML - LLMs & Agents' transitive-bullshit/agentic
add_repo_to_list 'ML - LLMs & Agents' agiresearch/OpenAGI
add_repo_to_list 'ML - LLMs & Agents' mayooear/ai-pdf-chatbot-langchain
add_repo_to_list 'ML - LLMs & Agents' kaixindelele/ChatPaper
add_repo_to_list 'ML - LLMs & Agents' ymcui/Chinese-LLaMA-Alpaca
add_repo_to_list 'ML - LLMs & Agents' nomic-ai/pygpt4all
add_repo_to_list 'ML - LLMs & Agents' ggml-org/ggml
add_repo_to_list 'ML - LLMs & Agents' deepspeedai/DeepSpeed
add_repo_to_list 'ML - LLMs & Agents' tatsu-lab/stanford_alpaca
add_repo_to_list 'ML - LLMs & Agents' basujindal/chatPDF
add_repo_to_list 'ML - LLMs & Agents' xlang-ai/instructor-embedding
add_repo_to_list 'ML - LLMs & Agents' gkamradt/langchain-tutorials
add_repo_to_list 'ML - LLMs & Agents' andylokandy/gpt-4-search
add_repo_to_list 'ML - LLMs & Agents' toolkit-ai/toolkit-ai
add_repo_to_list 'ML - LLMs & Agents' microsoft/JARVIS
add_repo_to_list 'ML - LLMs & Agents' pHaeusler/micro-agent
add_repo_to_list 'ML - LLMs & Agents' binary-husky/gpt_academic
add_repo_to_list 'ML - LLMs & Agents' nomic-ai/gpt4all
add_repo_to_list 'ML - LLMs & Agents' yoheinakajima/babyagi
add_repo_to_list 'ML - LLMs & Agents' Significant-Gravitas/AutoGPT
add_repo_to_list 'ML - LLMs & Agents' xNul/chat-llama-discord-bot
add_repo_to_list 'ML - LLMs & Agents' lm-sys/FastChat
add_repo_to_list 'ML - LLMs & Agents' corca-ai/EVAL
add_repo_to_list 'ML - LLMs & Agents' LAION-AI/Open-Assistant
add_repo_to_list 'ML - LLMs & Agents' langchain-ai/langchain
add_repo_to_list 'ML - LLMs & Agents' ggml-org/llama.cpp
add_repo_to_list 'ML - LLMs & Agents' openai/evals
add_repo_to_list 'ML - LLMs & Agents' meta-llama/llama
add_repo_to_list 'ML - LLMs & Agents' microsoft/LoRA

# ML - Vision & Images
add_repo_to_list 'ML - Vision & Images' facebookresearch/vjepa2
add_repo_to_list 'ML - Vision & Images' datalab-to/marker
add_repo_to_list 'ML - Vision & Images' Stability-AI/stablediffusion
add_repo_to_list 'ML - Vision & Images' facebookresearch/segment-anything
add_repo_to_list 'ML - Vision & Images' CompVis/latent-diffusion
add_repo_to_list 'ML - Vision & Images' CompVis/stable-diffusion
add_repo_to_list 'ML - Vision & Images' openai/consistency_models
add_repo_to_list 'ML - Vision & Images' openai/guided-diffusion
add_repo_to_list 'ML - Vision & Images' mlfoundations/open_flamingo
add_repo_to_list 'ML - Vision & Images' google-deepmind/alphafold
add_repo_to_list 'ML - Vision & Images' labdao/equibind
add_repo_to_list 'ML - Vision & Images' xvjiarui/GCNet
add_repo_to_list 'ML - Vision & Images' qqwweee/keras-yolo3
add_repo_to_list 'ML - Vision & Images' huggingface/transformers
add_repo_to_list 'ML - Vision & Images' tensorflow/tensorflow
add_repo_to_list 'ML - Vision & Images' opencv/opencv

# ML - NLP & Text
add_repo_to_list 'ML - NLP & Text' shibing624/text2vec
add_repo_to_list 'ML - NLP & Text' UKPLab/sentence-transformers
add_repo_to_list 'ML - NLP & Text' Unstructured-IO/unstructured
add_repo_to_list 'ML - NLP & Text' ku-nlp/jumanpp
add_repo_to_list 'ML - NLP & Text' tesseract-ocr/tesseract
add_repo_to_list 'ML - NLP & Text' adashofdata/nlp-in-python-tutorial
add_repo_to_list 'ML - NLP & Text' RasaHQ/rasa

# ML - General
add_repo_to_list 'ML - General' google-deepmind/alphaevolve_results
add_repo_to_list 'ML - General' microsoft/data-formulator
add_repo_to_list 'ML - General' TransformerOptimus/AutoNode
add_repo_to_list 'ML - General' deepspeedai/DeepSpeedExamples
add_repo_to_list 'ML - General' conceptofmind/LaMDA-rlhf-pytorch
add_repo_to_list 'ML - General' lucidrains/memorizing-transformers-pytorch
add_repo_to_list 'ML - General' facebookresearch/hydra
add_repo_to_list 'ML - General' karpathy/minGPT
add_repo_to_list 'ML - General' projectglow/glow
add_repo_to_list 'ML - General' kubeflow/katib
add_repo_to_list 'ML - General' kubeflow/fairing
add_repo_to_list 'ML - General' kubeflow/pipelines
add_repo_to_list 'ML - General' GoogleCloudPlatform/ai-platform-samples
add_repo_to_list 'ML - General' kubeflow/kubeflow
add_repo_to_list 'ML - General' argoproj/argo-workflows
add_repo_to_list 'ML - General' bigdatagenomics/adam
add_repo_to_list 'ML - General' torch/torch7
add_repo_to_list 'ML - General' facebookarchive/fbcunn

# ML - Trading & Finance
add_repo_to_list 'ML - Trading & Finance' PacktPublishing/Hands-On-Machine-Learning-for-Algorithmic-Trading
add_repo_to_list 'ML - Trading & Finance' jesse-ai/jesse
add_repo_to_list 'ML - Trading & Finance' quantopian/zipline
add_repo_to_list 'ML - Trading & Finance' quantopian/pyfolio
add_repo_to_list 'ML - Trading & Finance' cryptomon-io/whale-moves-indicator
add_repo_to_list 'ML - Trading & Finance' cryptomon-io/cnn-custom-indicators
add_repo_to_list 'ML - Trading & Finance' cryptomon-io/mlrp-and-kneighborsregressor
add_repo_to_list 'ML - Trading & Finance' discountry/gitchat-crypto-quant
add_repo_to_list 'ML - Trading & Finance' BitMEX/sample-market-maker
add_repo_to_list 'ML - Trading & Finance' yasinkuyu/binance-trader
add_repo_to_list 'ML - Trading & Finance' askmike/gekko
add_repo_to_list 'ML - Trading & Finance' CryptoSignal/Crypto-Signal
add_repo_to_list 'ML - Trading & Finance' gianlucamalato/machinelearning
add_repo_to_list 'ML - Trading & Finance' DeviaVir/zenbot
add_repo_to_list 'ML - Trading & Finance' thrasher-corp/gocryptotrader
add_repo_to_list 'ML - Trading & Finance' caitouwh/botvs
add_repo_to_list 'ML - Trading & Finance' knowm/XChange
add_repo_to_list 'ML - Trading & Finance' richox/okcoin-leeks-reaper
add_repo_to_list 'ML - Trading & Finance' Akagi201/cryptotrader
add_repo_to_list 'ML - Trading & Finance' miaolz123/samaritan
add_repo_to_list 'ML - Trading & Finance' liquality/atomicagent
add_repo_to_list 'ML - Trading & Finance' hummingbot/hummingbot
add_repo_to_list 'ML - Trading & Finance' peerchemist/finta
add_repo_to_list 'ML - Trading & Finance' facebook/prophet
add_repo_to_list 'ML - Trading & Finance' matplotlib/mplfinance
add_repo_to_list 'ML - Trading & Finance' alvarobartt/trendet
add_repo_to_list 'ML - Trading & Finance' alvarobartt/investpy
add_repo_to_list 'ML - Trading & Finance' fmzquant/strategies

# Quantum Computing
add_repo_to_list 'Quantum Computing' keisukefujii/QulacsExamples
add_repo_to_list 'Quantum Computing' microsoft/QuantumKatas
add_repo_to_list 'Quantum Computing' euphoricrhino/cg
add_repo_to_list 'Quantum Computing' euphoricrhino/sakurai-go
add_repo_to_list 'Quantum Computing' euphoricrhino/sakurai-notes
add_repo_to_list 'Quantum Computing' cristicmf/Quantum-Computing
add_repo_to_list 'Quantum Computing' ajz34/QCQI_exercises
add_repo_to_list 'Quantum Computing' ChenHuang94/John_Preskill_Quantum-Information-and-Computation
add_repo_to_list 'Quantum Computing' QMCPACK/qmc_workshop_2021
add_repo_to_list 'Quantum Computing' QMCPACK/qmcpack
add_repo_to_list 'Quantum Computing' quantumlib/OpenFermion
add_repo_to_list 'Quantum Computing' WagnerGroup/pyqmc
add_repo_to_list 'Quantum Computing' pyscf/pyscf
add_repo_to_list 'Quantum Computing' qutip/qutip
add_repo_to_list 'Quantum Computing' nwchemgit/nwchem
add_repo_to_list 'Quantum Computing' PennyLaneAI/pennylane
add_repo_to_list 'Quantum Computing' Yasuaki-Ito/GANSU

# Web - Frontend
add_repo_to_list 'Web - Frontend' facebook/react
add_repo_to_list 'Web - Frontend' vuejs/vue
add_repo_to_list 'Web - Frontend' withastro/astro
add_repo_to_list 'Web - Frontend' nuxt/nuxt
add_repo_to_list 'Web - Frontend' axios/axios
add_repo_to_list 'Web - Frontend' video-react/video-react
add_repo_to_list 'Web - Frontend' fontsource/fontsource
add_repo_to_list 'Web - Frontend' kenwheeler/slick
add_repo_to_list 'Web - Frontend' akiran/react-slick
add_repo_to_list 'Web - Frontend' nygardk/react-share
add_repo_to_list 'Web - Frontend' remix-run/react-router
add_repo_to_list 'Web - Frontend' buildo/react-placeholder
add_repo_to_list 'Web - Frontend' JedWatson/classnames
add_repo_to_list 'Web - Frontend' facebook/create-react-app
add_repo_to_list 'Web - Frontend' webpack/webpack-dev-server
add_repo_to_list 'Web - Frontend' akoidan/vue-webpack-typescript
add_repo_to_list 'Web - Frontend' google/material-design-lite
add_repo_to_list 'Web - Frontend' cheeriojs/cheerio
add_repo_to_list 'Web - Frontend' Automattic/node-canvas
add_repo_to_list 'Web - Frontend' kamens/jQuery-menu-aim
add_repo_to_list 'Web - Frontend' ded/qwery
add_repo_to_list 'Web - Frontend' ded/reqwest
add_repo_to_list 'Web - Frontend' ender-js/Ender

# Web - Backend
add_repo_to_list 'Web - Backend' encode/starlette
add_repo_to_list 'Web - Backend' sanic-org/sanic
add_repo_to_list 'Web - Backend' pallets/quart
add_repo_to_list 'Web - Backend' aio-libs/aiohttp
add_repo_to_list 'Web - Backend' nitrojs/nitro
add_repo_to_list 'Web - Backend' pallets/werkzeug
add_repo_to_list 'Web - Backend' pallets/flask
add_repo_to_list 'Web - Backend' benoitc/gunicorn
add_repo_to_list 'Web - Backend' GrahamDumpleton/mod_wsgi
add_repo_to_list 'Web - Backend' grisha/mod_python

# Web - Fullstack & SSG
add_repo_to_list 'Web - Fullstack & SSG' XPoet/hexo-theme-keep
add_repo_to_list 'Web - Fullstack & SSG' jasonlong/cayman-theme
add_repo_to_list 'Web - Fullstack & SSG' GitbookIO/gitbook
add_repo_to_list 'Web - Fullstack & SSG' gohugoio/hugo
add_repo_to_list 'Web - Fullstack & SSG' facebook/docusaurus
add_repo_to_list 'Web - Fullstack & SSG' cofess/hexo-theme-pure
add_repo_to_list 'Web - Fullstack & SSG' next-theme/hexo-theme-next
add_repo_to_list 'Web - Fullstack & SSG' getnikola/nikola
add_repo_to_list 'Web - Fullstack & SSG' hexojs/hexo-cli
add_repo_to_list 'Web - Fullstack & SSG' hexojs/hexo
add_repo_to_list 'Web - Fullstack & SSG' wzpan/hexo-theme-freemind
add_repo_to_list 'Web - Fullstack & SSG' litten/hexo-theme-yilia

# Blockchain & Crypto
add_repo_to_list 'Blockchain & Crypto' labdao/plex
add_repo_to_list 'Blockchain & Crypto' build-trust/ockam
add_repo_to_list 'Blockchain & Crypto' Quillhash/Solidity-Attack-Vectors
add_repo_to_list 'Blockchain & Crypto' weaviate/weaviate
add_repo_to_list 'Blockchain & Crypto' openai/chatgpt-retrieval-plugin
add_repo_to_list 'Blockchain & Crypto' bacalhau-project/bacalhau
add_repo_to_list 'Blockchain & Crypto' VitaDAO/VitaDAO-dapp
add_repo_to_list 'Blockchain & Crypto' DecentralizedScience/JournalApp
add_repo_to_list 'Blockchain & Crypto' DecentralBankDAO/usn
add_repo_to_list 'Blockchain & Crypto' CodeforDAO/contracts
add_repo_to_list 'Blockchain & Crypto' cosmos/cosmos-sdk
add_repo_to_list 'Blockchain & Crypto' ipfs/kubo
add_repo_to_list 'Blockchain & Crypto' multiverse-vcs/go-multiverse
add_repo_to_list 'Blockchain & Crypto' ipld/explore.ipld.io
add_repo_to_list 'Blockchain & Crypto' isomorphic-git/isomorphic-git
add_repo_to_list 'Blockchain & Crypto' TheTechTrap/Gitopia
add_repo_to_list 'Blockchain & Crypto' ceramicnetwork/go-ceramic
add_repo_to_list 'Blockchain & Crypto' ipfs/ipfs-companion
add_repo_to_list 'Blockchain & Crypto' urbit/urbit
add_repo_to_list 'Blockchain & Crypto' Mirror-Protocol/mirror-contracts
add_repo_to_list 'Blockchain & Crypto' Mirror-Protocol/terra-web-app
add_repo_to_list 'Blockchain & Crypto' howardwu/libsnark-tutorial
add_repo_to_list 'Blockchain & Crypto' z0r0z/helios
add_repo_to_list 'Blockchain & Crypto' mastodon/mastodon
add_repo_to_list 'Blockchain & Crypto' HelloZeroNet/ZeroNet
add_repo_to_list 'Blockchain & Crypto' ivanmolto/aracademic
add_repo_to_list 'Blockchain & Crypto' weavery/gitstamp.dev
add_repo_to_list 'Blockchain & Crypto' Tenderly/tenderly-cli
add_repo_to_list 'Blockchain & Crypto' ceramicstudio/web-playground
add_repo_to_list 'Blockchain & Crypto' terra-money/LocalTerra
add_repo_to_list 'Blockchain & Crypto' octopus-network/papers
add_repo_to_list 'Blockchain & Crypto' sanity-io/sanity
add_repo_to_list 'Blockchain & Crypto' district0x/ethlance
add_repo_to_list 'Blockchain & Crypto' hdwallet-io/python-hdwallet
add_repo_to_list 'Blockchain & Crypto' decentldotland/ANS
add_repo_to_list 'Blockchain & Crypto' CosmWasm/cw-plus
add_repo_to_list 'Blockchain & Crypto' Mintbase/mintbase-core
add_repo_to_list 'Blockchain & Crypto' metaplex-foundation/metaplex
add_repo_to_list 'Blockchain & Crypto' ourzora/core
add_repo_to_list 'Blockchain & Crypto' CosmWasm/cosmwasm
add_repo_to_list 'Blockchain & Crypto' oinfinance/oin
add_repo_to_list 'Blockchain & Crypto' nftport/solidity-contracts
add_repo_to_list 'Blockchain & Crypto' senpai-so/bedrock
add_repo_to_list 'Blockchain & Crypto' public-awesome/cw-nfts
add_repo_to_list 'Blockchain & Crypto' terra-money/classic-core
add_repo_to_list 'Blockchain & Crypto' blockscout/blockscout
add_repo_to_list 'Blockchain & Crypto' devdotxyz/eth-xyz
add_repo_to_list 'Blockchain & Crypto' ethersphere/bee
add_repo_to_list 'Blockchain & Crypto' OriginProtocol/origin
add_repo_to_list 'Blockchain & Crypto' DAO-Global-Hackathon/Open-Lane
add_repo_to_list 'Blockchain & Crypto' radicle-dev/radicle-upstream
add_repo_to_list 'Blockchain & Crypto' lightningnetwork/lnd
add_repo_to_list 'Blockchain & Crypto' Badger-Finance/badger-system
add_repo_to_list 'Blockchain & Crypto' Kishu-Inu/Kishu-Inu-Contracts
add_repo_to_list 'Blockchain & Crypto' dogecoin/dogecoin
add_repo_to_list 'Blockchain & Crypto' blockchain-etl/awesome-bigquery-views
add_repo_to_list 'Blockchain & Crypto' ProvableHQ/snarkOS
add_repo_to_list 'Blockchain & Crypto' L-KH/HOPR-Price
add_repo_to_list 'Blockchain & Crypto' hoprnet/assets
add_repo_to_list 'Blockchain & Crypto' hoprnet/hopr-community
add_repo_to_list 'Blockchain & Crypto' xrpsymbol/xrpsymbol.github.io
add_repo_to_list 'Blockchain & Crypto' skalenetwork/skale-consensus
add_repo_to_list 'Blockchain & Crypto' ethereum/eth2.0-pm
add_repo_to_list 'Blockchain & Crypto' Consensys/eth-lightwallet
add_repo_to_list 'Blockchain & Crypto' pedrobergamini/flashloaner-contract
add_repo_to_list 'Blockchain & Crypto' sky-ecosystem/dss
add_repo_to_list 'Blockchain & Crypto' celo-org/celo-monorepo
add_repo_to_list 'Blockchain & Crypto' ccxt/ccxt
add_repo_to_list 'Blockchain & Crypto' input-output-hk/mantis
add_repo_to_list 'Blockchain & Crypto' hoprnet/hoprnet
add_repo_to_list 'Blockchain & Crypto' sammchardy/python-binance
add_repo_to_list 'Blockchain & Crypto' Bablofil/binance-api
add_repo_to_list 'Blockchain & Crypto' KyberNetwork/developer-portal
add_repo_to_list 'Blockchain & Crypto' ethereum/pm
add_repo_to_list 'Blockchain & Crypto' binance/binance-spot-api-docs
add_repo_to_list 'Blockchain & Crypto' spesmilo/electrum
add_repo_to_list 'Blockchain & Crypto' dexX7/MasterBuilderOnline
add_repo_to_list 'Blockchain & Crypto' evias/omni-recovery-tool
add_repo_to_list 'Blockchain & Crypto' samr7/vanitygen
add_repo_to_list 'Blockchain & Crypto' inoutcode/ethereum_book
add_repo_to_list 'Blockchain & Crypto' DAppBoard/dappboard-documentation
add_repo_to_list 'Blockchain & Crypto' grandsmarquis/awesome-ethereum-analytics
add_repo_to_list 'Blockchain & Crypto' gobitfly/etherchain-light
add_repo_to_list 'Blockchain & Crypto' etherscan/ethvalidate
add_repo_to_list 'Blockchain & Crypto' jklepatch/eattheblocks
add_repo_to_list 'Blockchain & Crypto' yearn/yearn-vaults
add_repo_to_list 'Blockchain & Crypto' brownie-mix/aave-flashloan-mix
add_repo_to_list 'Blockchain & Crypto' eth-brownie/brownie
add_repo_to_list 'Blockchain & Crypto' bnb-chain/bsc
add_repo_to_list 'Blockchain & Crypto' OffchainLabs/prysm
add_repo_to_list 'Blockchain & Crypto' NomicFoundation/hardhat
add_repo_to_list 'Blockchain & Crypto' trufflesuite/truffle
add_repo_to_list 'Blockchain & Crypto' ipfs/ipfs-desktop
add_repo_to_list 'Blockchain & Crypto' vyperlang/vyper
add_repo_to_list 'Blockchain & Crypto' ethereum/serpent
add_repo_to_list 'Blockchain & Crypto' ivy-lang/ivy-bitcoin
add_repo_to_list 'Blockchain & Crypto' ethereum/py-evm
add_repo_to_list 'Blockchain & Crypto' ethereum/yellowpaper
add_repo_to_list 'Blockchain & Crypto' ethereum/devp2p
add_repo_to_list 'Blockchain & Crypto' aave/flashloan-box
add_repo_to_list 'Blockchain & Crypto' trufflesuite/drizzle
add_repo_to_list 'Blockchain & Crypto' ipfs/js-ipfs
add_repo_to_list 'Blockchain & Crypto' SuperblocksHQ/ethereum-studio
add_repo_to_list 'Blockchain & Crypto' flowchain/smart-contracts
add_repo_to_list 'Blockchain & Crypto' vechain/thor
add_repo_to_list 'Blockchain & Crypto' iotaledger-archive/iota.js
add_repo_to_list 'Blockchain & Crypto' blockchain-etl/ethereum-etl
add_repo_to_list 'Blockchain & Crypto' iancoleman/bip39
add_repo_to_list 'Blockchain & Crypto' trezor/python-mnemonic
add_repo_to_list 'Blockchain & Crypto' MetaMask/eth-simple-keyring
add_repo_to_list 'Blockchain & Crypto' MetaMask/KeyringController
add_repo_to_list 'Blockchain & Crypto' baking-bad/pytezos
add_repo_to_list 'Blockchain & Crypto' OpenKudos/python_client
add_repo_to_list 'Blockchain & Crypto' gitcoinco/gitcoin-erc721
add_repo_to_list 'Blockchain & Crypto' xdaichain/easy-staking-contracts
add_repo_to_list 'Blockchain & Crypto' xdaichain/stake-token
add_repo_to_list 'Blockchain & Crypto' omni/tokenbridge
add_repo_to_list 'Blockchain & Crypto' scaffold-eth/scaffold-eth
add_repo_to_list 'Blockchain & Crypto' hellobloom/share-kit
add_repo_to_list 'Blockchain & Crypto' BrightID/BrightID-SmartContract
add_repo_to_list 'Blockchain & Crypto' imerkle/arweave-ipfs
add_repo_to_list 'Blockchain & Crypto' stacks-archive/blockstack-browser
add_repo_to_list 'Blockchain & Crypto' kartojal/mecenas
add_repo_to_list 'Blockchain & Crypto' ToastWallet/core
add_repo_to_list 'Blockchain & Crypto' unlock-protocol/unlock
add_repo_to_list 'Blockchain & Crypto' ensdomains/ens-app
add_repo_to_list 'Blockchain & Crypto' matter-labs/zksync
add_repo_to_list 'Blockchain & Crypto' EthVM/EthVM
add_repo_to_list 'Blockchain & Crypto' nickfarrow/ethVanGen
add_repo_to_list 'Blockchain & Crypto' MyEtherWallet/MyEtherWallet
add_repo_to_list 'Blockchain & Crypto' nazariyv/ocean-data-leakage
add_repo_to_list 'Blockchain & Crypto' OpenZeppelin/openzeppelin-contracts
add_repo_to_list 'Blockchain & Crypto' stellar/stellar-core
add_repo_to_list 'Blockchain & Crypto' XRPLF/rippled
add_repo_to_list 'Blockchain & Crypto' raineorshine/solidity-repl
add_repo_to_list 'Blockchain & Crypto' 3box/3box
add_repo_to_list 'Blockchain & Crypto' bitbankinc/sample-market-making-bot
add_repo_to_list 'Blockchain & Crypto' trufflesuite/ganache-ui
add_repo_to_list 'Blockchain & Crypto' Uniswap/interface
add_repo_to_list 'Blockchain & Crypto' davidbau/dissect
add_repo_to_list 'Blockchain & Crypto' Kaktana/kaktana-react-lightweight-charts
add_repo_to_list 'Blockchain & Crypto' CommunityXYZ/community-js
add_repo_to_list 'Blockchain & Crypto' MikeHibbert/arweave-python-client
add_repo_to_list 'Blockchain & Crypto' ArweaveTeam/arweave
add_repo_to_list 'Blockchain & Crypto' bitcoin/bitcoin
add_repo_to_list 'Blockchain & Crypto' bitcoinvault/bitcoinvault
add_repo_to_list 'Blockchain & Crypto' ArweaveTeam/weavemail
add_repo_to_list 'Blockchain & Crypto' ethereum/solidity
add_repo_to_list 'Blockchain & Crypto' ethhub-io/ethhub
add_repo_to_list 'Blockchain & Crypto' ethereumbook/ethereumbook
add_repo_to_list 'Blockchain & Crypto' ethereum/EIPs
add_repo_to_list 'Blockchain & Crypto' ethereum/remix
add_repo_to_list 'Blockchain & Crypto' ethereum/go-ethereum
add_repo_to_list 'Blockchain & Crypto' blockchain-etl/blockchain-kubernetes
add_repo_to_list 'Blockchain & Crypto' gitcoinco/web
add_repo_to_list 'Blockchain & Crypto' Anish-Agnihotri/weve

# Data Science & Viz
add_repo_to_list 'Data Science & Viz' ray-project/ray
add_repo_to_list 'Data Science & Viz' PrefectHQ/prefect
add_repo_to_list 'Data Science & Viz' treasure-data/digdag
add_repo_to_list 'Data Science & Viz' gaogaotiantian/viztracer
add_repo_to_list 'Data Science & Viz' mindee/tawazi
add_repo_to_list 'Data Science & Viz' DavidTorpey/pydags
add_repo_to_list 'Data Science & Viz' taskflow/taskflow
add_repo_to_list 'Data Science & Viz' aws/graph-notebook
add_repo_to_list 'Data Science & Viz' CONP-PCNO/conp-dataset
add_repo_to_list 'Data Science & Viz' yutiansut/QUANTAXIS
add_repo_to_list 'Data Science & Viz' jupyter/nbdime
add_repo_to_list 'Data Science & Viz' nalepae/pandarallel
add_repo_to_list 'Data Science & Viz' src-d/jgscm
add_repo_to_list 'Data Science & Viz' bokeh/bokeh
add_repo_to_list 'Data Science & Viz' dask/dask
add_repo_to_list 'Data Science & Viz' python-visualization/folium
add_repo_to_list 'Data Science & Viz' plotly/dash
add_repo_to_list 'Data Science & Viz' mpld3/mpld3
add_repo_to_list 'Data Science & Viz' data-8/datascience
add_repo_to_list 'Data Science & Viz' litaotao/IPython-Dashboard
add_repo_to_list 'Data Science & Viz' nteract/bookstore
add_repo_to_list 'Data Science & Viz' apache/spark
add_repo_to_list 'Data Science & Viz' apache/flink
add_repo_to_list 'Data Science & Viz' postgres/postgres
add_repo_to_list 'Data Science & Viz' apache/zeppelin
add_repo_to_list 'Data Science & Viz' grafana/grafana
add_repo_to_list 'Data Science & Viz' polynote/polynote
add_repo_to_list 'Data Science & Viz' spark-notebook/spark-notebook
add_repo_to_list 'Data Science & Viz' apache/bahir
add_repo_to_list 'Data Science & Viz' san089/Udacity-Data-Engineering-Projects
add_repo_to_list 'Data Science & Viz' gopherdata/gophernotes
add_repo_to_list 'Data Science & Viz' googleapis/python-bigquery-sqlalchemy
add_repo_to_list 'Data Science & Viz' matplotlib/ipympl
add_repo_to_list 'Data Science & Viz' spyder-ide/spyder
add_repo_to_list 'Data Science & Viz' twitter/scalding
add_repo_to_list 'Data Science & Viz' spotify/scio
add_repo_to_list 'Data Science & Viz' almond-sh/almond
add_repo_to_list 'Data Science & Viz' elastic/elasticsearch
add_repo_to_list 'Data Science & Viz' twosigma/beakerx
add_repo_to_list 'Data Science & Viz' TU-Berlin-DIMA/i2

# DevOps & Infra
add_repo_to_list 'DevOps & Infra' DesktopECHO/Pi-Hole-for-WSL1
add_repo_to_list 'DevOps & Infra' actions/runner-images
add_repo_to_list 'DevOps & Infra' jupyterhub/zero-to-jupyterhub-k8s
add_repo_to_list 'DevOps & Infra' apache/kafka
add_repo_to_list 'DevOps & Infra' sameersbn/docker-postgresql
add_repo_to_list 'DevOps & Infra' Zenika/traefik-gke-demo
add_repo_to_list 'DevOps & Infra' OpenVPN/openvpn3
add_repo_to_list 'DevOps & Infra' gitpod-io/openvscode-server
add_repo_to_list 'DevOps & Infra' spinnaker/clouddriver
add_repo_to_list 'DevOps & Infra' logstash-plugins/logstash-output-slack
add_repo_to_list 'DevOps & Infra' graphite-project/graphite-web
add_repo_to_list 'DevOps & Infra' grafana/loki
add_repo_to_list 'DevOps & Infra' elastic/kibana
add_repo_to_list 'DevOps & Infra' jupyterhub/oauthenticator
add_repo_to_list 'DevOps & Infra' GoogleContainerTools/skaffold
add_repo_to_list 'DevOps & Infra' ahmetb/kubectx
add_repo_to_list 'DevOps & Infra' cert-manager/cert-manager
add_repo_to_list 'DevOps & Infra' rtyley/bfg-repo-cleaner
add_repo_to_list 'DevOps & Infra' dokku/dokku
add_repo_to_list 'DevOps & Infra' jupyterhub/ldapauthenticator
add_repo_to_list 'DevOps & Infra' berkeley-dsep-infra/nbzip
add_repo_to_list 'DevOps & Infra' coder/code-server
add_repo_to_list 'DevOps & Infra' ipython/ipyparallel
add_repo_to_list 'DevOps & Infra' ipython/ipykernel
add_repo_to_list 'DevOps & Infra' k3s-io/k3s
add_repo_to_list 'DevOps & Infra' googledatalab/pydatalab
add_repo_to_list 'DevOps & Infra' googledatalab/datalab
add_repo_to_list 'DevOps & Infra' jupyter/notebook
add_repo_to_list 'DevOps & Infra' jupyter-server/kernel_gateway
add_repo_to_list 'DevOps & Infra' ipython-contrib/jupyter_contrib_nbextensions
add_repo_to_list 'DevOps & Infra' kubernetes-sigs/kustomize
add_repo_to_list 'DevOps & Infra' kubernetes/minikube
add_repo_to_list 'DevOps & Infra' Netflix/chaosmonkey
add_repo_to_list 'DevOps & Infra' google/gvisor
add_repo_to_list 'DevOps & Infra' conda/conda
add_repo_to_list 'DevOps & Infra' avwo/whistle
add_repo_to_list 'DevOps & Infra' 10fish/shadowsocks
add_repo_to_list 'DevOps & Infra' docker-archive/toolbox
add_repo_to_list 'DevOps & Infra' progrium/entrykit
add_repo_to_list 'DevOps & Infra' libfuse/sshfs
add_repo_to_list 'DevOps & Infra' mosquito/ssi-server
add_repo_to_list 'DevOps & Infra' FelisCatus/SwitchyOmega
add_repo_to_list 'DevOps & Infra' shadowsocks/shadowsocks
add_repo_to_list 'DevOps & Infra' PowerDNS/pdns
add_repo_to_list 'DevOps & Infra' OpenVPN/openvpn
add_repo_to_list 'DevOps & Infra' xdissent/ievms
add_repo_to_list 'DevOps & Infra' vboxme/Portable-VirtualBox
add_repo_to_list 'DevOps & Infra' SoftEtherVPN/SoftEtherVPN
add_repo_to_list 'DevOps & Infra' serverless/serverless
add_repo_to_list 'DevOps & Infra' elastic/logstash
add_repo_to_list 'DevOps & Infra' knative/serving
add_repo_to_list 'DevOps & Infra' google/knative-gcp
add_repo_to_list 'DevOps & Infra' servicemesher/getting-started-with-knative
add_repo_to_list 'DevOps & Infra' kiwigrid/k8s-sidecar
add_repo_to_list 'DevOps & Infra' bitnami-labs/sealed-secrets
add_repo_to_list 'DevOps & Infra' GoogleCloudPlatform/cloud-builders-community
add_repo_to_list 'DevOps & Infra' docker-library/docs
add_repo_to_list 'DevOps & Infra' kserve/kserve
add_repo_to_list 'DevOps & Infra' hiddeco/cronjobber
add_repo_to_list 'DevOps & Infra' kubernetes/kubectl
add_repo_to_list 'DevOps & Infra' kubernetes/community
add_repo_to_list 'DevOps & Infra' GoogleCloudPlatform/container-engine-accelerators
add_repo_to_list 'DevOps & Infra' GoogleCloudPlatform/k8s-stackdriver
add_repo_to_list 'DevOps & Infra' kubernetes/metrics
add_repo_to_list 'DevOps & Infra' derailed/k9s
add_repo_to_list 'DevOps & Infra' google/containerregistry
add_repo_to_list 'DevOps & Infra' al4/docker-registry-list
add_repo_to_list 'DevOps & Infra' jupyterhub/jupyterhub
add_repo_to_list 'DevOps & Infra' apache/airflow

# Developer Tools
add_repo_to_list 'Developer Tools' extremecoders-re/pyinstxtractor
add_repo_to_list 'Developer Tools' mypyc/mypyc
add_repo_to_list 'Developer Tools' eModbus/eModbus
add_repo_to_list 'Developer Tools' pymodbus-dev/pymodbus
add_repo_to_list 'Developer Tools' cihai/cihai
add_repo_to_list 'Developer Tools' cihai/unihan-etl
add_repo_to_list 'Developer Tools' puppeteer/replay
add_repo_to_list 'Developer Tools' vvanglro/cf-clearance
add_repo_to_list 'Developer Tools' FlorianREGAZ/Python-Tls-Client
add_repo_to_list 'Developer Tools' puppeteer/puppeteer
add_repo_to_list 'Developer Tools' microsoft/playwright
add_repo_to_list 'Developer Tools' bogdanfinn/tls-client
add_repo_to_list 'Developer Tools' PuerkitoBio/goquery
add_repo_to_list 'Developer Tools' linweiyuan/go-chatgpt-api
add_repo_to_list 'Developer Tools' ultrafunkamsterdam/undetected-chromedriver
add_repo_to_list 'Developer Tools' weaviate/weaviate-python-client
add_repo_to_list 'Developer Tools' chathub-dev/chathub
add_repo_to_list 'Developer Tools' soimort/translate-shell
add_repo_to_list 'Developer Tools' maildev/maildev
add_repo_to_list 'Developer Tools' kovidgoyal/calibre
add_repo_to_list 'Developer Tools' pyatom/pyatom
add_repo_to_list 'Developer Tools' wechaty/python-wechaty
add_repo_to_list 'Developer Tools' marshmallow-code/marshmallow
add_repo_to_list 'Developer Tools' sgratzl/slack_cleaner2
add_repo_to_list 'Developer Tools' python/mypy
add_repo_to_list 'Developer Tools' urllib3/urllib3
add_repo_to_list 'Developer Tools' psf/requests
add_repo_to_list 'Developer Tools' pytest-dev/pluggy
add_repo_to_list 'Developer Tools' owenthereal/ccat
add_repo_to_list 'Developer Tools' bee-san/Ciphey
add_repo_to_list 'Developer Tools' alirezamika/autoscraper
add_repo_to_list 'Developer Tools' schollz/croc
add_repo_to_list 'Developer Tools' rocky/python-uncompyle6
add_repo_to_list 'Developer Tools' wibiti/uncompyle2
add_repo_to_list 'Developer Tools' zrax/pycdc
add_repo_to_list 'Developer Tools' mozillazg/pypy
add_repo_to_list 'Developer Tools' jython/jython3
add_repo_to_list 'Developer Tools' jlevy/the-art-of-command-line
add_repo_to_list 'Developer Tools' SeleniumHQ/selenium
add_repo_to_list 'Developer Tools' AnswerDotAI/nbdev
add_repo_to_list 'Developer Tools' google/clasp
add_repo_to_list 'Developer Tools' googleworkspace/apps-script-samples
add_repo_to_list 'Developer Tools' spite/WebVR-Extension
add_repo_to_list 'Developer Tools' luyishisi/shisi.eth-in-web3
add_repo_to_list 'Developer Tools' mkorpela/pabot
add_repo_to_list 'Developer Tools' DeronW/beautifulsoup
add_repo_to_list 'Developer Tools' fouber/page-monitor
add_repo_to_list 'Developer Tools' rubik/radon
add_repo_to_list 'Developer Tools' robotframework/RIDE
add_repo_to_list 'Developer Tools' kaonashi-tyc/Rewrite
add_repo_to_list 'Developer Tools' wayou/HiChat
add_repo_to_list 'Developer Tools' q2s2t/node-7z
add_repo_to_list 'Developer Tools' robotframework/robotframework
add_repo_to_list 'Developer Tools' JetBrains/intellij-community
add_repo_to_list 'Developer Tools' bartsolutions/simple-gmail-notes.chrome
add_repo_to_list 'Developer Tools' opendigg/awesome-github-wechat-weapp
add_repo_to_list 'Developer Tools' github/hubot-scripts
add_repo_to_list 'Developer Tools' github/github-services
add_repo_to_list 'Developer Tools' zulip/zulip
add_repo_to_list 'Developer Tools' RocketChat/Rocket.Chat
add_repo_to_list 'Developer Tools' moose-team/friends
add_repo_to_list 'Developer Tools' bilibili/flv.js
add_repo_to_list 'Developer Tools' itead/IoTgo
add_repo_to_list 'Developer Tools' paulstuart/ping
add_repo_to_list 'Developer Tools' DisposaBoy/GoSublime
add_repo_to_list 'Developer Tools' thorade/atom-language-modelica3
add_repo_to_list 'Developer Tools' atom/atom
add_repo_to_list 'Developer Tools' emscripten-core/emscripten
add_repo_to_list 'Developer Tools' tshort/openmodelica-javascript
add_repo_to_list 'Developer Tools' Ninputer/VBF
add_repo_to_list 'Developer Tools' modelica/ModelicaStandardLibrary
add_repo_to_list 'Developer Tools' jakesgordon/javascript-state-machine
add_repo_to_list 'Developer Tools' npm/npm
add_repo_to_list 'Developer Tools' UglyTroLL/Douban-Java-SDK-OAuth2
add_repo_to_list 'Developer Tools' fengli/ikindle_recipe
add_repo_to_list 'Developer Tools' fengli/autocomplete-redis
add_repo_to_list 'Developer Tools' ynakajima/ttf.js
add_repo_to_list 'Developer Tools' eastein/markdown-kindle
add_repo_to_list 'Developer Tools' koreader/kindlepdfviewer
add_repo_to_list 'Developer Tools' cnangel/pidgin-libqq
add_repo_to_list 'Developer Tools' xiehuc/pidgin-lwqq
add_repo_to_list 'Developer Tools' cookiecutter/cookiecutter
add_repo_to_list 'Developer Tools' phosphorjs/phosphor
add_repo_to_list 'Developer Tools' spf13/cobra
add_repo_to_list 'Developer Tools' winfsp/sshfs-win
add_repo_to_list 'Developer Tools' openssh/openssh-portable
add_repo_to_list 'Developer Tools' robertdavidgraham/masscan
add_repo_to_list 'Developer Tools' inconshreveable/ngrok
add_repo_to_list 'Developer Tools' SeaHOH/GotoX
add_repo_to_list 'Developer Tools' qgy18/proxy-demo
add_repo_to_list 'Developer Tools' rdp/specific_install
add_repo_to_list 'Developer Tools' rvm/rubygems-bundler
add_repo_to_list 'Developer Tools' rubygems/rubygems
add_repo_to_list 'Developer Tools' rubygems/bundler
add_repo_to_list 'Developer Tools' rubygems/rubygems.org
add_repo_to_list 'Developer Tools' googleapis/google-cloud-ruby
add_repo_to_list 'Developer Tools' googleapis/google-cloud-go
add_repo_to_list 'Developer Tools' golang/go
add_repo_to_list 'Developer Tools' Netflix/chaosmonkey
add_repo_to_list 'Developer Tools' googleapis/google-cloud-python
add_repo_to_list 'Developer Tools' fabioz/PyDev.Debugger
add_repo_to_list 'Developer Tools' easeflyer/gd_plugin
add_repo_to_list 'Developer Tools' SublimeText/VBScript

# Mobile Development
add_repo_to_list 'Mobile Development' a-ghorbani/pocketpal-ai
add_repo_to_list 'Mobile Development' flutter/flutter
add_repo_to_list 'Mobile Development' OlegLobakov/WarehouseControlSystem
add_repo_to_list 'Mobile Development' skydoves/chatgpt-android
add_repo_to_list 'Mobile Development' ColdGrub1384/Pyto
add_repo_to_list 'Mobile Development' beeware/briefcase-iOS-Xcode-template
add_repo_to_list 'Mobile Development' beeware/Python-Apple-support
add_repo_to_list 'Mobile Development' pedroslopez/whatsapp-web.js
add_repo_to_list 'Mobile Development' schwabe/ics-openvpn
add_repo_to_list 'Mobile Development' facebook/react-native
add_repo_to_list 'Mobile Development' brave/brave-browser
add_repo_to_list 'Mobile Development' Genymobile/scrcpy
add_repo_to_list 'Mobile Development' holzschu/Carnets
add_repo_to_list 'Mobile Development' CodeHubApp/CodeHub
add_repo_to_list 'Mobile Development' lunarfire/CC98Lite

# Docs & Learning
add_repo_to_list 'Docs & Learning' able8/weread-hot-booklists
add_repo_to_list 'Docs & Learning' programthink/books
add_repo_to_list 'Docs & Learning' dk-liang/Awesome-Visual-Transformer
add_repo_to_list 'Docs & Learning' imaurer/awesome-llm-json
add_repo_to_list 'Docs & Learning' bacalhau-project/examples
add_repo_to_list 'Docs & Learning' github/copilot-docs
add_repo_to_list 'Docs & Learning' nexussays/playerglobal
add_repo_to_list 'Docs & Learning' waylau/essential-netty-in-action
add_repo_to_list 'Docs & Learning' waylau/netty-4-user-guide-demos
add_repo_to_list 'Docs & Learning' doufen-org/tofu
add_repo_to_list 'Docs & Learning' mythsman/hexo-douban
add_repo_to_list 'Docs & Learning' TankNee/hexo-douban-card
add_repo_to_list 'Docs & Learning' mahavivo/nietzsche
add_repo_to_list 'Docs & Learning' NeuromatchAcademy/course-content
add_repo_to_list 'Docs & Learning' ttggs/hummingbot_chinese
add_repo_to_list 'Docs & Learning' torfsen/python-systemd-tutorial
add_repo_to_list 'Docs & Learning' moneytree/mt-link-javascript-sdk
add_repo_to_list 'Docs & Learning' bcpierce00/unison
add_repo_to_list 'Docs & Learning' gjhkael/cipher
add_repo_to_list 'Docs & Learning' marcosan93/Price-Forecaster
add_repo_to_list 'Docs & Learning' PerpetualSmile/Python-Painting-Doraemon
add_repo_to_list 'Docs & Learning' Arcucy/ArcLight
add_repo_to_list 'Docs & Learning' jupyter-book/jupyter-book
add_repo_to_list 'Docs & Learning' tallesl/Rich-Hickey-fanclub
add_repo_to_list 'Docs & Learning' smartnews/jpa-entity-generator
add_repo_to_list 'Docs & Learning' kubeflow/examples
add_repo_to_list 'Docs & Learning' jwasham/coding-interview-university
add_repo_to_list 'Docs & Learning' Jigsaw-Code/outline-apps
add_repo_to_list 'Docs & Learning' microsoft/MS-DOS
add_repo_to_list 'Docs & Learning' alexmt/argo-vs-jenkins
add_repo_to_list 'Docs & Learning' yoshiori/manager-readme
add_repo_to_list 'Docs & Learning' cheeaun/life
add_repo_to_list 'Docs & Learning' qyuhen/book
add_repo_to_list 'Docs & Learning' unknwon/the-way-to-go_ZH_CN
add_repo_to_list 'Docs & Learning' haoel/leetcode
add_repo_to_list 'Docs & Learning' ruanyf/es6tutorial
add_repo_to_list 'Docs & Learning' progit/progit
add_repo_to_list 'Docs & Learning' remote-jp/remote-in-japan
add_repo_to_list 'Docs & Learning' bssthu/system_identification_code_from_book
add_repo_to_list 'Docs & Learning' binbinyantai20161003/sys_identification
add_repo_to_list 'Docs & Learning' python-control/python-control
add_repo_to_list 'Docs & Learning' awslabs/amazon-kinesis-client-python
add_repo_to_list 'Docs & Learning' cosmos72/gomacro
add_repo_to_list 'Docs & Learning' facebookarchive/Flicks
add_repo_to_list 'Docs & Learning' googlecolab/open_in_colab
add_repo_to_list 'Docs & Learning' GoogleCloudPlatform/cloud-builders
add_repo_to_list 'Docs & Learning' feiskyer/kubernetes-handbook

# Other
add_repo_to_list 'Other' torvalds/linux
add_repo_to_list 'Other' BOINC/boinc
add_repo_to_list 'Other' kipoi/kipoi
add_repo_to_list 'Other' openmm/openmm
add_repo_to_list 'Other' rcsb/mmtf-python
add_repo_to_list 'Other' Sugimuralab/ImageBasedParameterInferenceForEpithelialMechanics
add_repo_to_list 'Other' stanfordnlp/pyvene
add_repo_to_list 'Other' odoo/odoo
add_repo_to_list 'Other' nijun008/weddingInvitations
add_repo_to_list 'Other' bmgdev/responsive-wedding
add_repo_to_list 'Other' hallee9000/wedding-invitation-for-programmers
add_repo_to_list 'Other' togethercomputer/OpenChatKit
add_repo_to_list 'Other' alvarosevilla95/autolang
add_repo_to_list 'Other' ALPECS/SentimentAnalysis
add_repo_to_list 'Other' biobootloader/wolverine
add_repo_to_list 'Other' pengbaolin/LLM-Augmenter
add_repo_to_list 'Other' chenfei-wu/TaskMatrix
add_repo_to_list 'Other' googlecolab/colabtools
add_repo_to_list 'Other' oreillymedia/biobuilder
add_repo_to_list 'Other' NeuroTechX/awesome-bci
add_repo_to_list 'Other' NeuroTechX/EEG-ExPy
add_repo_to_list 'Other' w3c/activitypub
add_repo_to_list 'Other' glymehrvrd/mpvoice
add_repo_to_list 'Other' zengmi2140/Arweave-lightpaper-chinese
add_repo_to_list 'Other' vasanthv/ahey
add_repo_to_list 'Other' sympy/sympy
add_repo_to_list 'Other' numpy/numpy
add_repo_to_list 'Other' facebookincubator/katran
add_repo_to_list 'Other' cloudflare/ebpf_exporter
add_repo_to_list 'Other' iovisor/kubectl-trace
add_repo_to_list 'Other' falcosecurity/falco
add_repo_to_list 'Other' cilium/cilium
add_repo_to_list 'Other' DavadDi/bpf_study
add_repo_to_list 'Other' bitbankinc/bitbank-api-docs
add_repo_to_list 'Other' smartnews/jpa-entity-generator
add_repo_to_list 'Other' mailmao/mailmao
add_repo_to_list 'Other' xluohome/phonedata
add_repo_to_list 'Other' QSCTech/tide-music
add_repo_to_list 'Other' jupyter/nbconvert
add_repo_to_list 'Other' jupyter/jupyter_core
add_repo_to_list 'Other' kubeflow-kale/kale
add_repo_to_list 'Other' JuliaLang/julia
add_repo_to_list 'Other' taosdata/TDengine
add_repo_to_list 'Other' saphirion/saphir
add_repo_to_list 'Other' rebol/rebol
add_repo_to_list 'Other' NetEase/pomelo
add_repo_to_list 'Other' Oxford-PTAM/PTAM-GPL
add_repo_to_list 'Other' XiaoMi/open-falcon

# Cleanup
if [[ "$USE_ASSOCIATIVE_ARRAY" == "false" ]] && [[ -f "$CACHE_FILE" ]]; then
    rm -f "$CACHE_FILE"
fi

echo ""
echo "Script finished!"
echo ""
echo "Features implemented:"
echo "✓ Automatic list ID retrieval by name"
echo "✓ Automatic list creation if missing"
echo "✓ Caching to avoid repeated API calls"
echo "✓ Error handling and validation"
echo "✓ Cross-platform bash compatibility"
echo ""
echo "You can view your lists at: https://github.com/stars"