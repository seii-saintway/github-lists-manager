# GitHub Repository Lists 自动管理脚本

这个脚本可以自动将仓库添加到 GitHub 的 repository lists 中。

## 功能特性

✅ **自动 LIST_ID 检索**：根据列表名称自动查找对应的 ID  
✅ **智能缓存**：同一个列表名称只查询一次 API  
✅ **自动创建列表**：如果列表不存在，自动创建  
✅ **完整错误处理**：检查所需工具和权限  
✅ **跨平台兼容**：支持 bash 3.2+ 和 bash 4+  
✅ **GraphQL API**：使用最新的 GitHub GraphQL API

## 前置要求

### 1. 安装依赖工具

```bash
# macOS
brew install gh jq

# Ubuntu/Debian  
sudo apt-get install gh jq

# CentOS/RHEL
sudo yum install gh jq
```

### 2. GitHub 认证

```bash
# 登录 GitHub
gh auth login

# 添加必需的 'user' scope
gh auth refresh -h github.com -s user
```

**重要**：`user` scope 是管理 repository lists 的必需权限。

## 使用方法

### 基本使用

```bash
# 使脚本可执行
chmod +x create_gh_lists.sh

# 运行脚本
./create_gh_lists.sh
```

### 测试功能

```bash
# 运行测试脚本（只读操作，不需要 user scope）
chmod +x test_script_logic.sh
./test_script_logic.sh
```

## 工作原理

### API 调用流程

1. **获取列表 ID**：
   ```graphql
   { viewer { lists(first: 100) { nodes { id name } } } }
   ```

2. **获取仓库 ID**：
   ```graphql
   { repository(owner: "owner", name: "repo") { id } }
   ```

3. **添加仓库到列表**：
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

### 缓存机制

- **Bash 4+**：使用关联数组 `declare -A LIST_ID_CACHE`
- **Bash 3.x**：使用临时文件 `/tmp/gh_list_cache_$$`

### 错误处理

脚本会检查并报告以下错误：
- GitHub CLI 未安装
- jq 未安装  
- 未认证 GitHub
- 缺少 'user' scope
- 列表不存在（自动创建）
- 仓库不存在或不可访问

## 故障排除

### 权限错误

```
Error: Missing required 'user' scope for GitHub CLI.
```

**解决方法**：
```bash
gh auth refresh -h github.com -s user
```

### API 调用失败

如果遇到 API 调用错误，检查：
1. 网络连接
2. GitHub 服务状态
3. 仓库是否存在且可访问
4. 列表是否已正确创建

### Bash 版本兼容性

脚本自动检测 bash 版本并使用适当的缓存方法：
- Bash 4+：关联数组
- Bash 3.x：临时文件

## 示例输出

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

## 技术细节

### GraphQL vs REST API

GitHub 的 repository lists 功能主要通过 GraphQL API 提供：
- REST API `/user/lists` 返回 404
- GraphQL API 提供完整的 lists 管理功能

### 权限范围

- `repo`：读取仓库信息
- `user`：管理用户的 repository lists（必需）

### 性能优化

- 缓存列表 ID 避免重复查询
- 批量处理时复用连接
- 错误时快速失败

## 贡献

如有问题或改进建议，请创建 issue 或提交 pull request。