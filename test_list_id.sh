#!/bin/bash
# Test script to verify LIST_ID retrieval functionality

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

echo "Testing LIST_ID retrieval..."
echo ""

# Try to get all user lists
echo "Fetching all user lists:"
gh api /user/lists | jq -r '.[] | "ID: \(.id), Name: \(.name)"' 2>/dev/null || {
    echo "No lists found or API call failed."
    echo "Note: GitHub repository lists might not be available via API yet."
}

echo ""
echo "Test completed."