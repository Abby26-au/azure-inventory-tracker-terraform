# AI Inventory Tracker on Azure

An event-driven inventory tracker. Each sale goes through a queue, a Python function updates the stock, and a daily workflow emails a restock list written by an AI model.

**Result:** in my outage test, 3 of 3 sales were saved, and the queue was empty 53 seconds after restart.

**Video walkthrough:** **Video walkthrough:** [Watch the 3-minute video](https://www.loom.com/share/9ad0505ccc4240a5bb16c81ba68a2a1a)

> This is a hands-on lab with sample data, not a production system. I built it from a guided lab, with corrected starter code and AI coaching. I deployed it, fixed the errors and tested it.

## Architecture

![Architecture](images/01-architecture.png)

**When a product sells:** the sale waits in a Service Bus queue. The function lowers the stock and records the sale in one transaction. A sale that fails 3 times moves to the dead-letter queue.

**Every day at 6:00 AM:** a Logic App reads the restock report from SQL, asks the AI model to write it as an email, and sends it. SQL does the math. The AI only writes the words.

## Test results

| Test | Result |
|---|---|
| Same sale sent twice | Stock stayed at 13, recorded once |
| Product that doesn't exist | 3 tries, then dead-letter queue |
| Function stopped, 3 sales sent | Queue empty in 53 seconds, stock 12 to 9, none lost |
| Scheduled email | Arrived at 6:00 AM with the same order amounts as SQL |

![Logs from the three tests](images/15-logs-prove-all-drills.png)

## Problems I fixed

| Problem | Cause | Fix |
|---|---|---|
| `ProvisioningDisabled` for SQL | New SQL servers were restricted in West US 2 for my subscription | Moved only the database to West US 3 |
| `no such host` for the AI account | My connection dropped during creation | Confirmed it existed in Azure, then ran `terraform import` |

![Finding the cause](images/04-finding-the-cause.png)

## What's in this repo

| Path | What it holds |
|---|---|
| `main.tf`, `variables.tf`, `outputs.tf` | The 23 Azure resources |
| `function_app/` | The Python function |
| `sql/` | Tables, sample data and the restock report |
| `logic_app/` | The AI request and email body to paste in the designer |
| `test_messages/` | The messages used in the tests |
| `images/` | Labeled screenshots |

## Run it yourself

You need an Azure subscription with access to Azure OpenAI, Terraform and the Azure CLI. The commands are for Windows PowerShell. Regional limits differ by subscription, so you may need other regions.

**1. Build**

```powershell
az login
Copy-Item terraform.tfvars.example terraform.tfvars   # then edit yourname
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

**2. Load the data**

In the Azure portal, open **InventoryDB**, then **Query editor**. Sign in with the SQL login (you may need to allow your IP address in the server's firewall), then run the files in `sql/` in order.

```powershell
terraform output -raw sql_password | Set-Clipboard
```

**3. Deploy the function**

```powershell
$rg  = terraform output -raw resource_group_name
$app = terraform output -raw function_app_name
tar.exe -a -c -f function_deploy.zip -C function_app host.json requirements.txt process_sale
az functionapp deployment source config-zip --resource-group $rg --name $app --src function_deploy.zip --build-remote true
```

**4. Send a test sale**

Open the queue's **Service Bus Explorer** in the portal and send `test_messages/1-normal-sale.json`. Laptop stock goes from 15 to 13.

**5. Build the daily email**

In the Logic App designer, add four blocks:

| Block | Setting |
|---|---|
| Recurrence | Every day at 6:00 AM in your time zone |
| SQL Server, Execute a SQL query (V2), named `Get_stock` | `SELECT * FROM RestockReport ORDER BY DaysLeft` |
| HTTP, named `Ask_AI` | POST to the `ai_url` output, header `Content-Type: application/json`, body from `logic_app/ai-request-body.json`, system-assigned managed identity, audience `https://cognitiveservices.azure.com` |
| Outlook.com, Send an email (V2) | Body from `logic_app/email-body.txt` |

**6. Clean up**

```powershell
terraform destroy
az group exists --name $rg   # should say false
```

Then remove the Logic App's access to your mailbox at microsoft.com/consent.

## Cost

I estimate under $1 when the lab is destroyed within a day. The SQL database is the main cost, at about $5 for a full month.

## Security notes

- The function and Logic App use managed identities for Service Bus, Key Vault and Azure OpenAI.
- Terraform generates the database password and stores it in Key Vault. It's also in the Terraform state file, so never commit state files.
- The database firewall allows Azure services. That's fine for a short lab, but a private endpoint is better for production.

## What I learned

- Compare Terraform's state with Azure before running a failed build again.
- A queue protects sales during an outage, but duplicates still need handling.
- A successful run doesn't prove the content is right, so I checked the AI email against SQL.

## What I'd improve

- An alert on the dead-letter queue
- Microsoft Entra sign-in for SQL, with no password
- Remote Terraform state and a deployment pipeline
- A plain-table email if the AI is unavailable
