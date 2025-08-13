# GitHub Lists Manager

An automated script to manage GitHub repository lists by adding repositories to categorized lists in bulk.

## Features

✅ **Automatic LIST_ID retrieval**: Automatically finds list IDs by name matching  
✅ **Smart caching**: Only queries the API once per list name  
✅ **Auto-create missing lists**: Automatically creates lists if they don't exist  
✅ **Comprehensive error handling**: Checks tools, permissions, and network  
✅ **Cross-platform compatibility**: Supports bash 3.2+ and bash 4+  
✅ **GraphQL API integration**: Uses the latest GitHub GraphQL API

## Prerequisites

### 1. Install Dependencies

```bash
# macOS
brew install gh jq

# Ubuntu/Debian  
sudo apt-get install gh jq

# CentOS/RHEL
sudo yum install gh jq
```

### 2. GitHub Authentication

```bash
# Login to GitHub
gh auth login

# Add required 'user' scope
gh auth refresh -h github.com -s user
```

**Important**: The `user` scope is required to manage repository lists.

## Usage

### Basic Usage

```bash
# Make script executable
chmod +x create_gh_lists.sh

# Run the script
./create_gh_lists.sh
```

### Test Functionality

```bash
# Run test script (read-only operations, no user scope needed)
chmod +x test_script_logic.sh
./test_script_logic.sh
```

## How It Works

### API Call Flow

1. **Get List IDs**:
   ```graphql
   { viewer { lists(first: 100) { nodes { id name } } } }
   ```

2. **Get Repository IDs**:
   ```graphql
   { repository(owner: "owner", name: "repo") { id } }
   ```

3. **Add Repository to List**:
   ```graphql
   mutation { 
     updateUserListsForItem(input: { 
       itemId: "repo_id", 
       listIds: ["list_id"] 
     }) { 
       item { ... on Repository { nameWithOwner } } 
     } 
   }
   ```

### Caching Mechanism

- **Bash 4+**: Uses associative arrays `declare -A LIST_ID_CACHE`
- **Bash 3.x**: Uses temporary files `/tmp/gh_list_cache_$$`

### Error Handling

The script checks and reports the following errors:
- GitHub CLI not installed
- jq not installed  
- Not authenticated with GitHub
- Missing 'user' scope
- List doesn't exist (auto-creates)
- Repository doesn't exist or is inaccessible

## File Structure

```
github-lists-manager/
├── create_gh_lists.sh      # Main script
├── test_script_logic.sh    # Logic test script
├── test_list_id.sh        # List ID test script
├── README.md              # English documentation
└── README_zh.md           # Chinese documentation
```

## Troubleshooting

### Permission Errors

```
Error: Missing required 'user' scope for GitHub CLI.
```

**Solution**:
```bash
gh auth refresh -h github.com -s user
```

### API Call Failures

If you encounter API call errors, check:
1. Network connection
2. GitHub service status
3. Repository exists and is accessible
4. Lists are properly created

### Bash Version Compatibility

The script automatically detects bash version and uses appropriate caching:
- Bash 4+: Associative arrays
- Bash 3.x: Temporary files

## Example Output

```
Adding repositories to existing GitHub Lists...
Note: Lists will be automatically detected by name.

Adding openai/gpt-oss to list 'ML - LLMs & Agents'...
✓ Found list ID: UL_kwDOADL3gc4AX0jj
✓ Found repository ID: MDEwOlJlcG9zaXRvcnk...
✓ Successfully added openai/gpt-oss to 'ML - LLMs & Agents'

Adding microsoft/vscode to list 'Developer Tools'...
✓ Found list ID: UL_kwDOADL3gc4AX0jc
✓ Found repository ID: MDEwOlJlcG9zaXRvcnk...
✓ Successfully added microsoft/vscode to 'Developer Tools'

Script finished!

Features implemented:
✓ Automatic list ID retrieval by name
✓ Automatic list creation if missing
✓ Caching to avoid repeated API calls
✓ Error handling and validation
✓ Cross-platform bash compatibility

You can view your lists at: https://github.com/stars
```

## Technical Details

### GraphQL vs REST API

GitHub's repository lists feature is primarily provided through GraphQL API:
- REST API `/user/lists` returns 404
- GraphQL API provides complete lists management functionality

### Permission Scopes

- `repo`: Read repository information
- `user`: Manage user's repository lists (required)

### Performance Optimizations

- Cache list IDs to avoid repeated queries
- Reuse connections during batch processing
- Fail fast on errors

## Repository Categories

The script includes predefined categories:
- **ML - LLMs & Agents**: Machine learning and AI repositories
- **ML - Vision & Images**: Computer vision and image processing
- **ML - NLP & Text**: Natural language processing
- **ML - General**: General machine learning tools
- **ML - Trading & Finance**: Financial ML and trading bots
- **Quantum Computing**: Quantum computing libraries
- **Web - Frontend**: Frontend frameworks and tools
- **Web - Backend**: Backend frameworks and APIs
- **Web - Fullstack & SSG**: Full-stack and static site generators
- **Blockchain & Crypto**: Blockchain and cryptocurrency projects
- **Data Science & Viz**: Data science and visualization tools
- **DevOps & Infra**: DevOps and infrastructure tools
- **Developer Tools**: Development utilities and libraries
- **Mobile Development**: Mobile app development
- **Docs & Learning**: Documentation and learning resources
- **Other**: Miscellaneous repositories

## Contributing

Issues and pull requests are welcome! Please feel free to contribute improvements.

## License

This project is open source. Feel free to use and modify as needed.