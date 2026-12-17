/**
 * Child class (instance based): constructors (overloaded), instance fields,
 * property (private set), instance + private methods.
 */
public with sharing class Cue_ScenarioChildService {

    private final Boolean verbose;
    private Integer callCount = 0;
    public String lastMessage { get; private set; }

    public Cue_ScenarioChildService() {
        this(false);
    }

    public Cue_ScenarioChildService(Boolean verbose) {
        this.verbose = verbose == true;
    }

    public String formatAccount(Account acc) {
        callCount++;

        if (acc == null) {
            lastMessage = 'No account';
            return lastMessage;
        }

        String name = Cue_ScenarioHelper.normalizeName(acc.Name);
        String text = name;

        if (verbose) {
            String industry = acc.Industry == null ? 'Unknown' : acc.Industry;
            Decimal revenue = 0;

            if (acc.AnnualRevenue != null) {
                revenue = acc.AnnualRevenue;
            }

            text = name + ' | ' + industry + ' | ' + Cue_ScenarioHelper.bucketAmount(revenue);
        }

        lastMessage = decorate(text);
        return lastMessage;
    }

    public List<String> formatAccounts(List<Account> accounts) {
        List<String> result = new List<String>();

        if (accounts == null) {
            return result;
        }

        for (Account acc : accounts) {
            result.add(formatAccount(acc));
        }

        return result;
    }

    public Decimal computeTotal(List<Opportunity> opportunities, String tier) {
        Decimal total = 0;

        if (opportunities == null) {
            return total;
        }

        for (Opportunity opp : opportunities) {
            if (opp == null || opp.Amount == null) {
                continue;
            }
            total += opp.Amount - Cue_ScenarioHelper.calculateDiscount(opp.Amount, tier);
        }

        return total;
    }

    public Integer getCallCount() {
        return callCount;
    }

    private String decorate(String text) {
        return '[' + callCount + '] ' + text;
    }
}