# Trako App Guide

How to do the main things in the app, with pictures. The names and amounts in them are made up.

- [Before you start](#before-you-start)
- [Home](#home)
- [Add an expense](#add-an-expense)
- [Split an expense](#split-an-expense)
- [See who owes you](#see-who-owes-you)
- [Move money between accounts](#move-money-between-accounts)
- [Plan a budget](#plan-a-budget)
- [See where the money goes](#see-where-the-money-goes)
- [Undo a change or a delete](#undo-a-change-or-a-delete)

## Before you start

On the first start, the phone app asks for the address of your Trako server. Then log in.

Open **Settings** (the gear at the top right) and add what you need:

- **Accounts**: where your money is, for example a bank account, a credit card and cash.
- **Categories**: what you spend it on, for example rent and groceries.
- **Contacts**: the people you share expenses with.

## Home

Home lists what you spent and earned in a month, newest first. The card at the top has the month's income and
expenses. The total balance also counts what was left from the months before.

<img src="images/home.png" width="280" alt="Home in December 2026: a total balance of 88,430 rupees, income 97,000, expenses 53,720, and below them the transactions by day, with Weekend cabin first.">

- Tap **+** at the top left to add something.
- Tap a transaction to change it.
- Swipe it to the left to delete it, or to the right to see its history.
- The arrows next to the month go to other months. **Monthly** and **Yearly** show totals.

## Add an expense

1. Tap **+** at the top left of Home. **Expense** is already selected.
2. Type in the amount, and pick the category and the account you paid from.
3. Give it a description, so that you can find it again.
4. Tap **Save**.

For money that you received, select **Income** first.

<img src="images/add-expense.png" width="280" alt="The New Transaction form with Expense selected: 9,000 rupees, today's date, category Entertainment, account Credit Card and the description Weekend cabin. Contacts to split with are below, and Save is at the bottom.">

## Split an expense

You paid for everyone and want to know who owes you what? In the **Splits** part of the form, tap each contact who
shares the expense, or tap **Add** to search for them. Then choose how to divide it:

- **Equal**: everyone pays the same.
- **Weights**: someone with weight 2 pays twice as much as someone with weight 1. Useful when a friend brings a partner.
- **Amounts**: you type in what someone pays. That amount is locked, and the others share the rest. Tap the lock to
  undo it.

The same expense in all three ways:

<p>
  <img src="images/split-equal.png" width="240" alt="9,000 rupees split equally: You, Asha Menon and Ben Carter pay 3,000 each.">
  <img src="images/split-weights.png" width="240" alt="The same 9,000 rupees split by weights: You and Asha have weight 1 and pay 2,250 each, Ben has weight 2 and pays 4,500.">
  <img src="images/split-amounts.png" width="240" alt="The same 9,000 rupees split by amounts: Ben's 4,000 is locked, You and Asha pay 2,500 each.">
</p>

To take someone out again, swipe their row to the left and tap the bin.

Your totals, budget and stats count the full amount of the expense, not only your part.

## See who owes you

Tap the **Splits** icon at the top of Home, between the search and the settings. It lists your contacts and what each
of them still owes you.

Tap a contact to see the expenses behind it. When they paid you back:

- Tap **Settle** to settle all of them.
- Tap one expense to settle only that one. Tap it again if it was a mistake.

The list of contacts, and the page of one of them:

<p>
  <img src="images/splits.png" width="280" alt="The Splits page: Ben Carter owes 5,400 rupees and Asha Menon 4,750. Chloe Martin and Dev Malik owe nothing.">
  <img src="images/contact-splits.png" width="280" alt="Asha Menon's page with the buttons Settle and Unsettle: Movie night is settled, three other expenses are pending, and the total amount due is 4,750 rupees.">
</p>

## Move money between accounts

A transfer moves money from one of your accounts to another, for example to your savings or from the bank to cash. It
changes the balance of both accounts, but it is neither income nor an expense.

1. Tap **+** and select **Transfer**.
2. Type in the amount and pick both accounts. The arrows swap them.
3. Tap **Save**.

<img src="images/transfer.png" width="280" alt="The New Transaction form with Transfer selected: 15,000 rupees from the account Bank to the account Savings, with a button that swaps them.">

## Plan a budget

In **Budget** you divide your money over your categories before you spend it.

1. **Available to Assign** is what you can still give to a category: this month's income and what was left from earlier
   months, without what is budgeted already.
2. Tap a category and type in how much it may cost this month.
3. The bar fills up as you spend. It turns red when you spent more than planned.

<img src="images/budget.png" width="280" alt="The budget for December 2026: 81,150 rupees available to assign, and a bar for each category. Bills has 660 rupees left, Shopping is 500 over its budget and red.">

## See where the money goes

**Stats** shows how much of your spending went to each category. At the top you choose the period (a week, a month, a
year or longer), expenses or income, and one account or all of them. Tap a category in the list to see its
transactions.

<img src="images/stats.png" width="280" alt="Stats for December 2026: a ring chart of 53,720 rupees of expenses, with rent as the largest part, and the list of categories with their amounts below it.">

## Undo a change or a delete

Trako keeps the earlier versions of a transaction, also after you delete it.

- **Undo a change**: swipe the transaction to the right on Home and tap **History**. It lists each
  change with its date and, for example, the old and the new amount. Tap **Revert** next to a change to return to how
  it was before.
- **Bring back something you deleted**: open **Settings**, then **Transaction History**, and tap **Deleted**. Tap
  **Restore**, and the transaction is back with its splits.

The history of one transaction, and the deleted ones:

<p>
  <img src="images/history.png" width="280" alt="The history of Winter jacket: created with 4,900 rupees, then its amount changed from 4,900 to 4,500. Both entries have a Revert button.">
  <img src="images/recycle-bin.png" width="280" alt="Transaction History with the filter Deleted: the deleted transaction Gym trial, 700 rupees, with a Restore button.">
</p>

## More guides

- [CLI Guide](https://github.com/SouravDas25/Trako/blob/main/cli/README.md): use Trako from a terminal.
- [Startup Guide](https://github.com/SouravDas25/Trako/blob/main/README-STARTUP.md): run the server and the app yourself.
- [External login](external-auth.md): let people log in through your own auth server.
