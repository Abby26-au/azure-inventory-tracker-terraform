variable "yourname" {
  description = "Short suffix that makes your resource names unique."
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9]{3,11}$", var.yourname))
    error_message = "Use 3 to 11 lowercase letters and numbers, with no spaces or dashes."
  }
}

variable "location" {
  description = "Region for the Function and most resources. Needs a Y1 quota of 1."
  type        = string
  default     = "West US 2"
}

variable "sql_location" {
  description = "Region for SQL. Separate, because some regions block new SQL servers."
  type        = string
  default     = "West US 3"
}

variable "ai_location" {
  description = "Region for the AI account. Separate, because not every region offers every model."
  type        = string
  default     = "East US 2"
}

variable "ai_model" {
  description = "The AI model that writes the morning email."
  type        = object({ name = string, version = string })
  default     = { name = "gpt-5-mini", version = "2025-08-07" }
}

variable "tags" {
  type = map(string)
  default = {
    project    = "inventory-tracker"
    managed_by = "terraform"
  }
}
