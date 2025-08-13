#!/bin/bash
# Test script logic without user scope requirement

# Use bash 4+ features if available, otherwise use alternative approach
if [[ ${BASH_VERSION%%.*} -ge 4 ]]; then
    declare -A LIST_ID_CACHE
    USE_ASSOCIATIVE_ARRAY=true
else
    USE_ASSOCIATIVE_ARRAY=false
fi

set -e

# Check if required tools are installed
if ! command -v gh &> /dev/null; then
    echo "Error: GitHub CLI (gh) is not installed."
    exit 1
fi

if ! command -v jq &> /dev/null; then
    echo "Error: jq is not installed."
    exit 1
fi

# Check if user is authenticated with GitHub
if ! gh auth status &> /dev/null; then
    echo "Error: Not authenticated with GitHub."
    exit 1
fi

echo "Testing script logic (read-only operations)..."
echo ""

# Cache file for list IDs (alternative to associative arrays)
CACHE_FILE="/tmp/gh_list_cache_$$"

# Function to get list ID by name using GraphQL
get_list_id() {
    local list_name="$1"
    
    # Check if we already have this ID cached
    if [[ -f "$CACHE_FILE" ]] && grep -q "^$list_name:" "$CACHE_FILE"; then
        grep "^$list_name:" "$CACHE_FILE" | cut -d: -f2
        return 0
    fi
    
    # Get all user lists using GraphQL and find the one with matching name
    local lists_json
    lists_json=$(gh api graphql --field query='{ viewer { lists(first: 100) { nodes { id name } } } }' 2>/dev/null)
    
    if [[ $? -ne 0 ]]; then
        echo "Error: Failed to retrieve user lists." >&2
        return 1
    fi
    
    # Parse JSON to find list ID by name
    local list_id
    list_id=$(echo "$lists_json" | jq -r ".data.viewer.lists.nodes[] | select(.name == \"$list_name\") | .id" 2>/dev/null)
    
    if [[ -z "$list_id" || "$list_id" == "null" ]]; then
        echo "List '$list_name' not found."
        return 1
    fi
    
    # Cache the result
    echo "$list_name:$list_id" >> "$CACHE_FILE"
    echo "$list_id"
    return 0
}

# Test function to simulate adding repository to list
test_add_repo_to_list() {
    local list_name="$1"
    local repo="$2"
    
    echo "Testing: Would add $repo to list '$list_name'..."
    
    # Get the list ID for this list name
    local list_id
    list_id=$(get_list_id "$list_name")
    
    if [[ $? -ne 0 ]]; then
        echo "  ✗ List ID retrieval failed"
        return 1
    fi
    
    echo "  ✓ Found list ID: $list_id"
    
    # Get repository ID
    local owner="${repo%/*}"
    local repo_name="${repo#*/}"
    local repo_id
    repo_id=$(gh api graphql --field query="{ repository(owner: \"$owner\", name: \"$repo_name\") { id } }" 2>/dev/null | jq -r '.data.repository.id')
    
    if [[ -z "$repo_id" || "$repo_id" == "null" ]]; then
        echo "  ✗ Repository $repo not found or inaccessible"
        return 1
    fi
    
    echo "  ✓ Found repository ID: $repo_id"
    echo "  ✓ All prerequisites met for adding $repo to '$list_name'"
    return 0
}

# Test a few repositories
echo "Testing with existing lists and repositories:"
echo ""

test_add_repo_to_list 'Other' 'torvalds/linux'
echo ""
test_add_repo_to_list 'Developer Tools' 'microsoft/vscode'
echo ""
test_add_repo_to_list 'Nonexistent List' 'github/github'
echo ""

echo "Test completed successfully!"